package dev.evox.evox_app

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.os.Bundle
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * EVOX Operator: lets the app read the screen and tap / type for the user's task.
 * It only acts when the app asks (one step at a time); it never runs on its own.
 * Passwords are never read: their text is replaced by an empty string.
 */
class EvoxAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile var instance: EvoxAccessibilityService? = null
        const val MAX_NODES = 150
    }

    // Nodes of the LAST snapshot, by id. A snapshot is only valid until the next one.
    private var nodes: List<AccessibilityNodeInfo> = emptyList()

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    /** True while a task runs. Then the VOLUME DOWN key is the emergency stop. */
    @Volatile var operating = false
    @Volatile private var stopFlag = false

    fun takeStopRequest(): Boolean {
        val was = stopFlag
        stopFlag = false
        return was
    }

    override fun onKeyEvent(event: KeyEvent): Boolean {
        if (operating && event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
            if (event.action == KeyEvent.ACTION_DOWN) stopFlag = true
            return true // consume the key while a task runs
        }
        return super.onKeyEvent(event)
    }

    /** Brings the EVOX app back in front (to ask the user a question). */
    fun bringAppToFront(): Boolean {
        val intent = packageManager.getLaunchIntentForPackage(packageName) ?: return false
        intent.addFlags(
            android.content.Intent.FLAG_ACTIVITY_NEW_TASK or
                android.content.Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP,
        )
        return try {
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}
    override fun onInterrupt() {}

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        instance = null
        return super.onUnbind(intent)
    }

    /** What is on the screen now: a list of maps the Dart side can send to the server. */
    fun snapshot(): Map<String, Any> {
        val root = rootInActiveWindow ?: return mapOf("package" to "", "nodes" to emptyList<Any>())
        val found = ArrayList<AccessibilityNodeInfo>()
        val out = ArrayList<Map<String, Any>>()
        collect(root, found, out)
        nodes = found
        return mapOf("package" to (root.packageName?.toString() ?: ""), "nodes" to out)
    }

    private fun collect(
        node: AccessibilityNodeInfo,
        found: MutableList<AccessibilityNodeInfo>,
        out: MutableList<Map<String, Any>>,
    ) {
        if (found.size >= MAX_NODES) return
        if (node.isVisibleToUser) {
            val text = node.text?.toString() ?: ""
            val desc = node.contentDescription?.toString() ?: ""
            val interesting = text.isNotEmpty() || desc.isNotEmpty() || node.isClickable ||
                node.isEditable || node.isScrollable
            if (interesting) {
                val kind = when {
                    node.isEditable -> "edit"
                    node.isClickable -> "button"
                    text.isNotEmpty() -> "text"
                    else -> "other"
                }
                val id = found.size
                found.add(node)
                out.add(
                    mapOf(
                        "id" to id,
                        "text" to (if (node.isPassword) "" else text),
                        "desc" to desc,
                        "kind" to kind,
                        "click" to node.isClickable,
                        "edit" to node.isEditable,
                        "scroll" to node.isScrollable,
                        "password" to node.isPassword,
                    ),
                )
            }
        }
        for (i in 0 until node.childCount) {
            val child = node.getChild(i) ?: continue
            collect(child, found, out)
        }
    }

    private fun node(id: Int): AccessibilityNodeInfo? = nodes.getOrNull(id)

    fun click(id: Int): Boolean {
        var n: AccessibilityNodeInfo? = node(id) ?: return false
        n?.refresh()
        // Tap the nearest clickable parent when the text itself is not clickable.
        while (n != null && !n.isClickable) n = n.parent
        return n?.performAction(AccessibilityNodeInfo.ACTION_CLICK) ?: false
    }

    fun setText(id: Int, text: String): Boolean {
        val n = node(id) ?: return false
        if (n.isPassword) return false // never type into a password field
        n.performAction(AccessibilityNodeInfo.ACTION_FOCUS)
        val args = Bundle()
        args.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
        return n.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
    }

    fun scroll(id: Int, down: Boolean): Boolean {
        var n: AccessibilityNodeInfo? = node(id) ?: return false
        while (n != null && !n.isScrollable) n = n.parent
        val action = if (down) AccessibilityNodeInfo.ACTION_SCROLL_FORWARD
        else AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
        return n?.performAction(action) ?: false
    }

    fun back(): Boolean = performGlobalAction(GLOBAL_ACTION_BACK)
    fun home(): Boolean = performGlobalAction(GLOBAL_ACTION_HOME)
}
