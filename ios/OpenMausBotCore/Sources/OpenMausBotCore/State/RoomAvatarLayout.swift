import Foundation

/// 群聊默认成员头像集合布局：最多展示前 6 个成员，超出部分不显示，与 Web 端 `RoomAvatar.tsx` 完全对齐。
public struct RoomAvatarGridPlan: Sendable, Equatable {
    public let rows: [[Int]]
    public let columns: Int
    public let rowCount: Int
    public let visibleCount: Int

    public static let maxVisibleMembers = 6

    public static func plan(memberCount: Int) -> RoomAvatarGridPlan {
        let count = min(max(0, memberCount), maxVisibleMembers)
        switch count {
        case 0:
            return RoomAvatarGridPlan(rows: [], columns: 1, rowCount: 1, visibleCount: 0)
        case 1:
            return RoomAvatarGridPlan(rows: [[0]], columns: 1, rowCount: 1, visibleCount: 1)
        case 2:
            return RoomAvatarGridPlan(rows: [[0, 1]], columns: 2, rowCount: 1, visibleCount: 2)
        case 3:
            return RoomAvatarGridPlan(rows: [[0], [1, 2]], columns: 2, rowCount: 2, visibleCount: 3)
        case 4:
            return RoomAvatarGridPlan(rows: [[0, 1], [2, 3]], columns: 2, rowCount: 2, visibleCount: 4)
        case 5:
            return RoomAvatarGridPlan(rows: [[0, 1], [2, 3, 4]], columns: 3, rowCount: 2, visibleCount: 5)
        default:
            return RoomAvatarGridPlan(rows: [[0, 1, 2], [3, 4, 5]], columns: 3, rowCount: 2, visibleCount: 6)
        }
    }
}
