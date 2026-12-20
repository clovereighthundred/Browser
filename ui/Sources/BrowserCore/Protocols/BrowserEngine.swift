import AppKit
import Foundation

@MainActor
public protocol BrowserEngine: AnyObject {
    /// The observable state and native page view both stay alive for the life of a tab.
    var state: BrowserState { get }
    var pageView: NSView { get }

    func load(_ url: URL)
    func goBack()
    func goForward()
    func reload()
    func stop()
}
