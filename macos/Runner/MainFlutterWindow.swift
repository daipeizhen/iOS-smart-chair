import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  // 保留原視窗尺寸，掛載 Flutter 畫面並註冊外掛。
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
