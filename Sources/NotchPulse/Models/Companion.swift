import Foundation

/// Stable preference values are independent of the Chinese display names.
enum Companion: String, CaseIterable {
    case onigiri, puffer, octopus, radish

    var name: String {
        switch self {
        case .onigiri: return "饭团课长"
        case .puffer: return "气鼓河豚"
        case .octopus: return "八爪码农"
        case .radish: return "暴走萝卜"
        }
    }

    var signature: SessionActivityState {
        switch self {
        case .onigiri, .puffer: return .waitingApproval
        case .octopus: return .running
        case .radish: return .error
        }
    }

    var quip: String {
        switch self {
        case .onigiri: return "签个字。就差你了。"
        case .puffer: return "没催你，我天生就这么圆。"
        case .octopus: return "四只手写代码，四只手改回来。"
        case .radish: return "我卡住了。先别拔。"
        }
    }
}
