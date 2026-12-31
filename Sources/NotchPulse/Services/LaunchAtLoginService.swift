import Foundation
import ServiceManagement

final class LaunchAtLoginService {
    static let shared = LaunchAtLoginService()
    private init() {}

    var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    var statusDescription: String {
        if #available(macOS 13.0, *) {
            switch SMAppService.mainApp.status {
            case .enabled: return "已开启开机自启"
            case .requiresApproval: return "需在系统设置中批准"
            case .notRegistered: return "未开启"
            case .notFound: return "请从 .app 包运行后开启"
            @unknown default: return "未知状态"
            }
        }
        return "需 macOS 13+"
    }

    @discardableResult
    func setEnabled(_ enable: Bool) -> (ok: Bool, message: String) {
        guard #available(macOS 13.0, *) else {
            return (false, "仅支持 macOS 13 及以上")
        }
        do {
            if enable {
                try SMAppService.mainApp.register()
                return (isEnabled, statusDescription)
            } else {
                try SMAppService.mainApp.unregister()
                return (true, "已关闭登录时自动启动")
            }
        } catch {
            return (false, "设置开机自启失败：\(error.localizedDescription)")
        }
    }
}
