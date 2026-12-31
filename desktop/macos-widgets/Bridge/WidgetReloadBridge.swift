import Foundation
import WidgetKit

/// Exported C ABI symbol loaded dynamically (`dlopen`) by CarbonTrack Desktop's Rust backend
/// so `WidgetCenter.shared.reloadAllTimelines()` runs in-process under CarbonTrack's main bundle.
@_cdecl("carbontrack_reload_widgets")
public func carbontrack_reload_widgets() {
    WidgetCenter.shared.reloadAllTimelines()
}
