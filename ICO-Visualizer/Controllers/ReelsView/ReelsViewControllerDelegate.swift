import Foundation

protocol ReelsViewControllerDelegate: AnyObject {
    func reloadView(newIndexs: [IndexPath])
    func reloadCollection()
    func showReelsError(_ message: String)
}
