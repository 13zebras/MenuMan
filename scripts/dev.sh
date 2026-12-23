#!/usr/bin/env bash
# Single entry point for dev tasks:
#   ./scripts/dev.sh setup      install the tools and git hooks, and generate the Xcode project (once after cloning)
#   ./scripts/dev.sh generate   regenerate MenuMan.xcodeproj from project.yml
#   ./scripts/dev.sh format     format the code
#   ./scripts/dev.sh lint       check the formatting and the lint rules; changes nothing
#   ./scripts/dev.sh test       run the unit tests, and the test of ui-test-summary.sh
#   ./scripts/dev.sh build      compile the DEV app and the UI tests, unsigned
#   ./scripts/dev.sh check      lint, test, and build; --full runs every UI test in a VM too
#   ./scripts/dev.sh release-build [--notarize]
#                               build the Release app, signed with Developer ID, in build/release.noindex;
#                               --notarize uploads it to Apple and staples the ticket
#   ./scripts/dev.sh install    build the DEV app, signed, and put it in ~/Applications
#   ./scripts/dev.sh ui-test <test id>
#                               run UI tests on this Mac, such as MenuManUITests/MenuBarTests; --all runs every one
#   ./scripts/dev.sh [--vm 2] vm-ui-test <test id>
#                               ui-test in a VM, on a copy of this checkout; the results go to build/vm-runs
#   ./scripts/dev.sh [--vm 2] vm-install
#                               install in a VM, on a copy of this checkout
#   ./scripts/dev.sh [--vm 2] vm '<command>'
#                               run a command in a VM, in its copy of the project
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT=MenuMan.xcodeproj
# `.noindex` keeps Spotlight from offering the copies built here alongside the installed apps.
DERIVED_DATA=build/DerivedData.noindex
DEV_APP="DEV MenuMan.app"
# Private values, not in git: DEVELOPMENT_TEAM (Apple team ID), NOTARY_PROFILE (Keychain profile for notarytool),
# VM_1 and VM_2 (user@address), and VM_KEY (SSH key for the VMs). Only signing, notarizing, and the VMs need them.
# PRIVATE_WORDS is for check-private.sh.
[[ ! -r scripts/local.sh ]] || source scripts/local.sh
export DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM:-} # for project.yml

# An option, not a variable in front: a coding agent's sandbox lets out only commands that start with ./scripts/dev.sh.
VM=1
if [[ ${1:-} == --vm ]]; then
    VM=${2:?usage: ./scripts/dev.sh --vm <1 or 2> <command>}
    shift 2
fi
case $VM in
    1) VM_HOST=${VM_1:-} ;;
    2) VM_HOST=${VM_2:-} ;;
    *) echo "error: there are VMs 1 and 2" >&2 && exit 1 ;;
esac
VM_PROJECT=/Users/test/Projects/MenuMan
VM_SSH="ssh -i ${VM_KEY:-} -o IdentitiesOnly=yes -o BatchMode=yes"
# A VM that stops answering ends an SSH call within a minute, rather than leaving it waiting.
VM_SSH+=" -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=4"
# Shared with another project, whose UI tests use the same VMs' screens.
VM_LOCK=/tmp/vm-ui-test.lock

fail() {
    echo "error: $*" >&2
    exit 1
}
vm() {
    [[ -n $VM_HOST ]] || fail "set VM_$VM and VM_KEY in scripts/local.sh"
    $VM_SSH "$VM_HOST" "mkdir -p $VM_PROJECT && cd $VM_PROJECT || exit; $1"
}

# `vm_run` sets IN_VM to the VM's number. The VM gets a generated project, since it has no xcodegen.
generate() { [[ -n ${IN_VM:-} ]] || xcodegen generate --quiet; }
# An SSH session can't use the login keychain that the VM's desktop has unlocked, so codesign fails there
# (errSecInternalComponent). The VM keeps its user's password in a file that only that user can read.
unlock_keychain() {
    [[ -n ${IN_VM:-} ]] || return 0
    local password keychain=~/Library/Keychains/login.keychain-db
    password=$(cat ~/.login-keychain-password)
    security unlock-keychain -p "$password" "$keychain"
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
}
build() { xcodebuild -project "$PROJECT" -scheme MenuMan -derivedDataPath "$DERIVED_DATA" "$@"; }
# Each app that Xcode builds is registered with macOS, so a copy left here could open in place of the installed one.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
forget_built_apps() {
    local app
    for app in "$DERIVED_DATA"/Build/Products/{Debug,Release}/*.app; do
        [[ -d $app ]] || continue
        "$LSREGISTER" -u "$app" 2>/dev/null || true
        rm -rf "$app"
    done
}
require_test_id() {
    [[ -n ${1:-} ]] || fail "name the UI tests to run, such as MenuManUITests/MenuBarTests." \
        "--all runs every one: only when the user agrees to it"
}

# Lets go of the VM, and stops the run if it's still going. The run is its own process group.
end_vm_run() {
    vm "g=\$(cat $VM_LOCK/group 2>/dev/null) && /bin/kill -TERM -- -\$g 2>/dev/null; rm -rf $VM_LOCK" || true
}
# Copies this checkout to the VM, and runs a dev.sh command on it there.
vm_run() {
    local run answered state
    vm "test -r ~/.login-keychain-password" ||
        fail "VM $VM ($VM_HOST) doesn't answer, or has no ~/.login-keychain-password to unlock its keychain with"
    # One run at a time in each VM, from any checkout: only one mkdir can make the folder.
    echo "$(hostname -s):$PWD, pid $$, since $(date '+%Y-%m-%d %H:%M:%S')" |
        vm "mkdir $VM_LOCK 2>/dev/null && cat >$VM_LOCK/holder" ||
        fail "VM $VM is busy: $(vm "cat $VM_LOCK/holder" || true). Wait, or use the other VM. If no run is left," \
            "remove the lock: ./scripts/dev.sh --vm $VM vm 'rm -rf $VM_LOCK'"
    trap end_vm_run EXIT
    # A run from a checkout without the lock, or from Xcode in the VM.
    if vm "pgrep -qx xcodebuild"; then
        fail "VM $VM is already running xcodebuild; wait for it to finish"
    fi
    generate
    # Only source goes over, never build products: the VM's Xcode may be another version.
    rsync -a --delete -e "$VM_SSH" --exclude .git --exclude .dev --exclude .claude --exclude /build/ \
        --exclude .build/ --exclude DerivedData/ --exclude .swiftpm/ --exclude xcuserdata/ \
        --exclude '*.xcuserstate' --exclude .DS_Store ./ "$VM_HOST:$VM_PROJECT/"
    run=build/vm-runs/$(date +%Y-%m-%d-%H%M%S)-vm$VM
    # The run goes on in the VM by itself, and this asks for its exit status with short SSH calls: one SSH session that
    # waits for the tests can hang after they have ended.
    vm "mkdir -p $run && echo \$\$ >$VM_LOCK/group || exit
        IN_VM=$VM RESULT_BUNDLE=$run/result.xcresult nohup sh -c './scripts/dev.sh $*; echo \$? >$run/status' \
        >$run/output.txt 2>&1 </dev/null &"
    answered=$SECONDS
    state=running
    while [[ $state == running ]]; do
        sleep 5
        # The status is read again after the run is found to be gone, since it may have ended in between.
        if state=$(vm "cat $run/status 2>/dev/null || { /bin/kill -0 -- -\$(cat $VM_LOCK/group) 2>/dev/null &&
            echo running; } || cat $run/status 2>/dev/null || echo gone"); then
            answered=$SECONDS
        else
            ((SECONDS - answered < 300)) || fail "VM $VM didn't answer for 5 minutes"
            state=running
        fi
    done
    mkdir -p "$run"
    rsync -a -e "$VM_SSH" "$VM_HOST:$VM_PROJECT/$run/" "$run/"
    cat "$run/output.txt"
    echo "Results in $run"
    [[ $state != gone ]] || fail "the run in VM $VM ended without an exit status"
    exit "$state"
}

case "${1:-}" in
    setup)
        for tool in xcodegen swiftformat swiftlint; do
            command -v "$tool" >/dev/null || brew install "$tool"
        done
        git config core.hooksPath scripts/hooks
        generate
        ;;
    generate)
        generate
        ;;
    format)
        swiftformat --quiet .
        ;;
    lint)
        swiftformat --lint .
        swiftlint lint --strict --quiet
        ;;
    test)
        swift test --package-path Packages/MenuManCore --quiet
        scripts/ui-test-summary-test.sh
        ;;
    build)
        generate
        build -configuration Debug -destination platform=macOS CODE_SIGNING_ALLOWED=NO -quiet build-for-testing
        forget_built_apps
        ;;
    check)
        ./scripts/dev.sh lint
        ./scripts/dev.sh test
        ./scripts/dev.sh build
        [[ ${2:-} != --full ]] || ./scripts/dev.sh --vm "$VM" vm-ui-test --all
        ;;
    release-build)
        [[ ${2:-} != --notarize || -n ${NOTARY_PROFILE:-} ]] || fail "set NOTARY_PROFILE in scripts/local.sh"
        generate
        build -configuration Release -destination generic/platform=macOS -quiet build
        out=build/release.noindex
        app=$out/MenuMan.app
        rm -rf "$out"
        mkdir -p "$out"
        ditto "$DERIVED_DATA/Build/Products/Release/MenuMan.app" "$app"
        forget_built_apps
        codesign --verify --strict --deep "$app"
        # Notarization needs the Developer ID authority, the timestamp, and the runtime flag.
        codesign --display -vv "$app"
        if [[ ${2:-} == --notarize ]]; then
            ditto -c -k --keepParent "$app" "$out/MenuMan.zip"
            xcrun notarytool submit "$out/MenuMan.zip" --keychain-profile "$NOTARY_PROFILE" --wait
            # This fails if Apple refused the app.
            xcrun stapler staple "$app"
            spctl --assess --type execute -vv "$app"
        fi
        echo "Built $app"
        ;;
    install)
        installed=~/Applications/$DEV_APP
        ! pgrep -qf "$installed/Contents/MacOS/" || fail "$installed is running. Quit it, and run this again"
        generate
        unlock_keychain
        build -configuration Debug -destination platform=macOS -allowProvisioningUpdates -quiet build
        mkdir -p ~/Applications
        rm -rf "$installed"
        ditto "$DERIVED_DATA/Build/Products/Debug/$DEV_APP" "$installed"
        forget_built_apps
        echo "Installed $installed"
        ;;
    ui-test)
        require_test_id "${2:-}"
        # The tests start their own copy, and the two copies would turn the same switches on and off. The running copy
        # isn't quit and started again here: its lists would be gone, and someone may be looking at it.
        if pgrep -qx "${DEV_APP%.app}"; then
            quit="Quit it"
            [[ -z ${IN_VM:-} ]] || quit+=" with ./scripts/dev.sh --vm $IN_VM vm 'pkill -x \"${DEV_APP%.app}\"'"
            fail "${DEV_APP%.app} is already running, and the UI tests fail next to it. They also empty its Hidden" \
                "and Always Hidden lists, so note them first. $quit, and run this again"
        fi
        generate
        unlock_keychain
        only=()
        [[ $2 == --all ]] || only=("-only-testing:$2")
        build -destination platform=macOS -allowProvisioningUpdates \
            ${RESULT_BUNDLE:+-resultBundlePath "$RESULT_BUNDLE"} test ${only[@]+"${only[@]}"} 2>&1 |
            scripts/ui-test-summary.sh "$2" || status=$?
        forget_built_apps
        [[ -z ${status:-} ]] || fail "not every UI test ran and passed"
        ;;
    vm-ui-test)
        require_test_id "${2:-}"
        vm_run ui-test "$2"
        ;;
    vm-install)
        vm_run install
        ;;
    vm)
        vm "${2:?usage: ./scripts/dev.sh vm '<command>'}"
        ;;
    *)
        sed -n '2,/^set /{/^#/p;}' "$0"
        exit 1
        ;;
esac
