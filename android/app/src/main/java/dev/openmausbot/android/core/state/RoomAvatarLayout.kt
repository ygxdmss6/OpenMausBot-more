package dev.openmausbot.android.core.state

/**
 * 群聊默认成员头像集合布局：最多展示前 6 位成员，超出部分不显示，与 iOS/Web 端完全一致。
 */
data class RoomAvatarGridPlan(
    val rows: List<List<Int>>,
    val columns: Int,
    val rowCount: Int,
    val visibleCount: Int,
) {
    companion object {
        const val MAX_VISIBLE_MEMBERS = 6

        fun plan(memberCount: Int): RoomAvatarGridPlan {
            val count = memberCount.coerceIn(0, MAX_VISIBLE_MEMBERS)
            return when (count) {
                0 -> RoomAvatarGridPlan(emptyList(), 1, 1, 0)
                1 -> RoomAvatarGridPlan(listOf(listOf(0)), 1, 1, 1)
                2 -> RoomAvatarGridPlan(listOf(listOf(0, 1)), 2, 1, 2)
                3 -> RoomAvatarGridPlan(listOf(listOf(0), listOf(1, 2)), 2, 2, 3)
                4 -> RoomAvatarGridPlan(listOf(listOf(0, 1), listOf(2, 3)), 2, 2, 4)
                5 -> RoomAvatarGridPlan(listOf(listOf(0, 1), listOf(2, 3, 4)), 3, 2, 5)
                else -> RoomAvatarGridPlan(listOf(listOf(0, 1, 2), listOf(3, 4, 5)), 3, 2, 6)
            }
        }
    }
}
