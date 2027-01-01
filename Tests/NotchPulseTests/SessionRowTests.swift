import AppKit
import SwiftUI
import XCTest
@testable import NotchPulse

@MainActor
final class SessionRowTests: XCTestCase {
    private func session(_ title: String = "检查项目构建") -> AgentSession {
        AgentSession(id: "build", title: title, source: .claudeCode, promptPreview: "", currentAction: "",
                     tasks: [], state: .running, startedAt: .now, updatedAt: .now, jumpTargetApp: "Claude")
    }

    func testPromptDerivedTitleAndDuplicateActionAreShownOnce() {
        let prompt = "检查项目构建和测试状态"
        for title in ["检查项目构建…", "检查项目构建...", prompt] {
            var item = session(title)
            item.promptPreview = "你： \(prompt)"
            item.currentAction = prompt
            XCTAssertEqual(SessionRowText(session: item, expanded: false, showsActionCard: false).title, title)
            let text = SessionRowText(session: item, expanded: true, showsActionCard: false)
            XCTAssertEqual(text.title, prompt)
            XCTAssertNil(text.prompt)
            XCTAssertNil(text.action)
        }
    }

    func testSharedPromptPrefixDoesNotHideDifferentInstruction() {
        var item = session("请帮我检查 NotchPulse 的构建配置")
        item.promptPreview = "你: 请帮我检查 NotchPulse 的任务清单"
        item.currentAction = "运行 swift test"
        let text = SessionRowText(session: item, expanded: true, showsActionCard: false)
        XCTAssertEqual(text.title, item.title)
        XCTAssertEqual(text.prompt, item.promptPreview)
        XCTAssertEqual(text.action, item.currentAction)
        let waiting = SessionRowText(session: item, expanded: true, showsActionCard: true)
        XCTAssertNil(waiting.action)
        XCTAssertEqual(waiting.prompt, item.promptPreview)
    }

    func testApprovalOverridesOutdatedLiveStatusUntilMonitorCatchesUp() {
        var item = session()
        XCTAssertEqual(item.recencyText, "运行中")
        XCTAssertEqual(SessionRowText(session: item, expanded: true, showsActionCard: true).recency, "刚刚")
        item.source = .iTerm2
        item.state = .idle
        item.updatedAt = Date().addingTimeInterval(-150)
        XCTAssertEqual(item.recencyText, "空闲")
        XCTAssertEqual(SessionRowText(session: item, expanded: false, showsActionCard: true).recency, "2m前")
    }

    private func height(_ item: AgentSession, state: AppState, expanded: Bool, width: CGFloat) -> CGFloat {
        let row = SessionAccordionRowView(session: item, isExpanded: expanded, hasPendingApproval: false) {}
            .environmentObject(state)
            .frame(width: width)
        return NSHostingView(rootView: row).fittingSize.height
    }

    func testSingleLineRowsKeepTheirHeightOnExternalAndNotchedDisplays() {
        _ = NSApplication.shared
        let state = makeState()
        for width: CGFloat in [492, 532] {
            let baseline = height(session(), state: state, expanded: false, width: width)
            XCTAssertGreaterThanOrEqual(baseline, 28)
            var item = session(String(repeating: "中英文长标题 Test ", count: 8))
            item.secondaryBadge = "iTerm2"
            item.tasks = [TaskStep(title: "Test", status: .inProgress)]
            for source in AgentSource.allCases {
                item.source = source
                item.state = .waitingApproval
                XCTAssertEqual(height(item, state: state, expanded: false, width: width), baseline, accuracy: 0.5,
                               "\(source) should not wrap at \(width)pt")
            }
        }
    }

    func testDetailsGrowOnlyForVisibleContent() {
        _ = NSApplication.shared
        let state = makeState()
        var item = session()
        func expandedHeight() -> CGFloat {
            height(item, state: state, expanded: true, width: 492)
        }
        let header = height(item, state: state, expanded: false, width: 492)
        XCTAssertEqual(expandedHeight(), header, accuracy: 0.5)
        item.tasks = (0..<7).map { TaskStep(title: "第 \($0) 项", status: .pending) }
        let compactTasks = expandedHeight()
        XCTAssertGreaterThan(compactTasks, header)
        state.expandAllTasks = true
        XCTAssertGreaterThan(expandedHeight(), compactTasks)
        for index in item.tasks.indices { item.tasks[index].status = .done }
        XCTAssertEqual(expandedHeight(), header, accuracy: 0.5)
        item.state = .waitingApproval
        item.pendingHumanPrompt = "选择一个构建目标"
        XCTAssertGreaterThan(expandedHeight(), header)
    }
}
