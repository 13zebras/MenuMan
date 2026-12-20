// List every palette input source (Keyboard Viewer, Emoji & Symbols) with its id.
import Carbon

let filter = [kTISPropertyInputSourceCategory: kTISCategoryPaletteInputSource as Any] as CFDictionary
let list = (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]) ?? []
for source in list {
    func text(_ key: CFString) -> String {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return "?" }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }
    print(text(kTISPropertyLocalizedName), "|", text(kTISPropertyInputSourceID), "|", text(kTISPropertyInputSourceType))
}
print("count", list.count)
