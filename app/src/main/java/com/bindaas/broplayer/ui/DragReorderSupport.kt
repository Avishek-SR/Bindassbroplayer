package com.bindaas.broplayer.ui

import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.lazy.LazyListItemInfo
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.dp
import com.bindaas.broplayer.data.LiveChannel
import com.bindaas.broplayer.data.MediaCategory
import kotlinx.coroutines.isActive

fun applyCustomCategoryOrder(
    categories: List<MediaCategory>,
    orderedIds: List<String>
): List<MediaCategory> {
    if (orderedIds.isEmpty() || categories.size <= 1) return categories
    val rank = HashMap<String, Int>(orderedIds.size)
    orderedIds.forEachIndexed { idx, id -> rank[id] = idx }
    return categories.sortedBy { rank[it.id] ?: Int.MAX_VALUE }
}

fun applyCustomChannelOrder(
    channels: List<LiveChannel>,
    orderedIds: List<String>
): List<LiveChannel> {
    if (orderedIds.isEmpty() || channels.size <= 1) return channels
    val rank = HashMap<String, Int>(orderedIds.size)
    orderedIds.forEachIndexed { idx, id -> rank[id] = idx }
    return channels.sortedBy { rank[it.id] ?: Int.MAX_VALUE }
}

@Stable
class DragReorderState<T> {
    var draggingKey by mutableStateOf<Any?>(null)
        internal set
    var activeList by mutableStateOf<List<T>?>(null)
        internal set
    internal var fingerY by mutableFloatStateOf(0f)
    internal var grabOffsetInItem by mutableFloatStateOf(0f)
    internal var lastSwapAtMs by mutableStateOf(0L)
    internal var pendingReleaseList by mutableStateOf<List<T>?>(null)

    fun isDragging(): Boolean = draggingKey != null

    fun translationYFor(key: Any, listState: LazyListState): Float {
        if (draggingKey != key) return 0f
        val info = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.key == key } ?: return 0f
        val desiredTop = fingerY - grabOffsetInItem
        return desiredTop - info.offset
    }
}

@Composable
fun <T> rememberDragReorderState(): DragReorderState<T> {
    return remember { DragReorderState() }
}

fun <T> Modifier.lazyDragReorderContainer(
    listState: LazyListState,
    dragState: DragReorderState<T>,
    items: List<T>,
    itemKey: (T) -> Any,
    isDraggableKey: (Any) -> Boolean,
    onCommitOrder: (List<T>) -> Unit
): Modifier = composed {
    val latestItems by rememberUpdatedState(items)
    val latestOnCommit by rememberUpdatedState(onCommitOrder)
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    val edgeZonePx = with(density) { 64.dp.toPx() }
    val maxScrollPxPerSec = with(density) { 540.dp.toPx() }

    // Clear post-drop preview once upstream items have updated cleanly
    LaunchedEffect(items) {
        if (dragState.draggingKey == null && dragState.pendingReleaseList != null) {
            dragState.pendingReleaseList = null
        }
    }

    fun trySwapUnderFinger() {
        val currentKey = dragState.draggingKey ?: return
        val now = android.os.SystemClock.uptimeMillis()
        if (now - dragState.lastSwapAtMs < 38L) return

        val working = dragState.activeList ?: return
        val visible = listState.layoutInfo.visibleItemsInfo
        val curInfo = visible.firstOrNull { it.key == currentKey } ?: return
        val desiredTop = dragState.fingerY - dragState.grabOffsetInItem
        val desiredCenter = desiredTop + curInfo.size * 0.5f

        val modelIdx = working.indexOfFirst { itemKey(it) == currentKey }
        if (modelIdx < 0) return

        var targetInfo: LazyListItemInfo? = null
        val visIdx = visible.indexOf(curInfo)
        if (visIdx >= 0) {
            val next = visible.getOrNull(visIdx + 1)
            val prev = visible.getOrNull(visIdx - 1)
            if (next != null && isDraggableKey(next.key) && desiredCenter > next.offset + next.size * 0.5f) {
                targetInfo = next
            } else if (prev != null && isDraggableKey(prev.key) && desiredCenter < prev.offset + prev.size * 0.5f) {
                targetInfo = prev
            }
        }
        val target = targetInfo ?: return
        val targetModelIdx = working.indexOfFirst { itemKey(it) == target.key }
        if (targetModelIdx < 0 || targetModelIdx == modelIdx) return

        // Preserve LazyColumn first visible scroll anchor so index-0 swaps don't jump the viewport
        val firstVisIdx = listState.firstVisibleItemIndex
        val firstVisOff = listState.firstVisibleItemScrollOffset

        val updated = working.toMutableList()
        val moved = updated.removeAt(modelIdx)
        updated.add(targetModelIdx, moved)
        dragState.activeList = updated
        dragState.lastSwapAtMs = now
        listState.requestScrollToItem(firstVisIdx, firstVisOff)
        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }

    // Continuous 60fps auto-scroll loop while holding near top or bottom edge
    LaunchedEffect(dragState.draggingKey) {
        if (dragState.draggingKey == null) return@LaunchedEffect
        var lastFrameTime = 0L
        while (isActive && dragState.draggingKey != null) {
            withFrameMillis { frameTimeMs ->
                val dtSec = if (lastFrameTime == 0L) 0.016f else ((frameTimeMs - lastFrameTime).coerceIn(4L, 48L) / 1000f)
                lastFrameTime = frameTimeMs

                val vpStart = listState.layoutInfo.viewportStartOffset.toFloat()
                val vpEnd = listState.layoutInfo.viewportEndOffset.toFloat()
                val fy = dragState.fingerY

                val deltaScroll = when {
                    fy < vpStart + edgeZonePx && listState.canScrollBackward -> {
                        val intensity = ((vpStart + edgeZonePx - fy) / edgeZonePx).coerceIn(0.15f, 1.0f)
                        -maxScrollPxPerSec * intensity * dtSec
                    }
                    fy > vpEnd - edgeZonePx && listState.canScrollForward -> {
                        val intensity = ((fy - (vpEnd - edgeZonePx)) / edgeZonePx).coerceIn(0.15f, 1.0f)
                        maxScrollPxPerSec * intensity * dtSec
                    }
                    else -> 0f
                }

                if (deltaScroll != 0f) {
                    listState.dispatchRawDelta(deltaScroll)
                    trySwapUnderFinger()
                }
            }
        }
    }

    this.pointerInput(listState, dragState) {
        detectDragGesturesAfterLongPress(
            onDragStart = { offset ->
                val hit = listState.layoutInfo.visibleItemsInfo.firstOrNull { info ->
                    offset.y >= info.offset &&
                        offset.y <= info.offset + info.size &&
                        isDraggableKey(info.key)
                }
                if (hit != null && latestItems.size > 1) {
                    dragState.pendingReleaseList = null
                    dragState.activeList = latestItems.toList()
                    dragState.draggingKey = hit.key
                    dragState.fingerY = offset.y
                    dragState.grabOffsetInItem = offset.y - hit.offset
                    dragState.lastSwapAtMs = 0L
                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                }
            },
            onDrag = { change, dragAmount ->
                if (dragState.draggingKey == null) return@detectDragGesturesAfterLongPress
                change.consume()
                dragState.fingerY = (dragState.fingerY + dragAmount.y).coerceIn(
                    listState.layoutInfo.viewportStartOffset.toFloat(),
                    listState.layoutInfo.viewportEndOffset.toFloat()
                )
                trySwapUnderFinger()
            },
            onDragEnd = {
                val finalOrder = dragState.activeList
                dragState.draggingKey = null
                dragState.activeList = null
                if (finalOrder != null && finalOrder.isNotEmpty()) {
                    dragState.pendingReleaseList = finalOrder
                    latestOnCommit(finalOrder)
                }
            },
            onDragCancel = {
                dragState.draggingKey = null
                dragState.activeList = null
                dragState.pendingReleaseList = null
            }
        )
    }
}
