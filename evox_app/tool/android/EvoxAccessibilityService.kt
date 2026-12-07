package dev.evox.evox_app

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.app.KeyguardManager
import android.graphics.Path
import android.graphics.Rect
import android.os.Bundle
import android.os.PowerManager
import android.util.DisplayMetrics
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
        const val MAX_NODES = 250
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
    fun bringAppToFront(wake: Boolean = false): Boolean {
        val intent = packageManager.getLaunchIntentForPackage(packageName) ?: return false
        // "wake" lets EVOX light the screen and show itself over the lock screen (this one launch only).
        intent.putExtra("evox_wake", wake)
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


    // ------------------------------------------------------------------ lock-screen test
    @Volatile var lastUnlockLog: String = "এখনো কোনো পরীক্ষা চালানো হয়নি।"
    @Volatile private var unlockRunning = false

    /** Starts the test after [delaySeconds]. The log is kept in [lastUnlockLog]. */
    fun startUnlockTest(delaySeconds: Int): Boolean {
        if (unlockRunning) return false
        val pin = PinVault.read(this) ?: return false
        unlockRunning = true
        lastUnlockLog = "পরীক্ষা শুরু হবে ${delaySeconds} সেকেন্ড পরে। এখন পাওয়ার বোতাম চেপে ফোন লক করুন।"
        Thread {
            val log = StringBuilder()
            try {
                Thread.sleep(delaySeconds * 1000L)
                unlock(pin, log)
            } catch (e: Exception) {
                log.append("ত্রুটি: ${e.javaClass.simpleName} ${e.message}\n")
            } finally {
                lastUnlockLog = log.toString()
                unlockRunning = false
            }
        }.start()
        return true
    }

    private fun step(log: StringBuilder, text: String) {
        log.append(text).append('\n')
    }

    @Suppress("DEPRECATION")
    private fun wakeScreen(): Boolean {
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        val wl = pm.newWakeLock(
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
            "evox:unlock",
        )
        wl.acquire(15000)
        return pm.isInteractive
    }

    private fun swipeUp(): Boolean {
        val m = DisplayMetrics()
        @Suppress("DEPRECATION")
        (getSystemService(WINDOW_SERVICE) as android.view.WindowManager).defaultDisplay.getRealMetrics(m)
        val path = Path()
        path.moveTo(m.widthPixels / 2f, m.heightPixels * 0.85f)
        path.lineTo(m.widthPixels / 2f, m.heightPixels * 0.25f)
        val latch = java.util.concurrent.CountDownLatch(1)
        var ok = false
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, 350))
            .build()
        val sent = dispatchGesture(
            gesture,
            object : GestureResultCallback() {
                override fun onCompleted(g: GestureDescription?) { ok = true; latch.countDown() }
                override fun onCancelled(g: GestureDescription?) { latch.countDown() }
            },
            null,
        )
        if (!sent) return false
        latch.await(3, java.util.concurrent.TimeUnit.SECONDS)
        return ok
    }

    /** All visible nodes of every window (also the lock screen), with their on-screen position. */
    private fun allNodes(): List<AccessibilityNodeInfo> {
        val out = ArrayList<AccessibilityNodeInfo>()
        fun walk(n: AccessibilityNodeInfo?) {
            if (n == null || out.size > 400) return
            out.add(n)
            for (i in 0 until n.childCount) walk(n.getChild(i))
        }
        for (w in windows) walk(w.root)
        if (out.isEmpty()) walk(rootInActiveWindow)
        return out
    }

    private fun findDigit(d: Char): AccessibilityNodeInfo? =
        allNodes().firstOrNull {
            val t = it.text?.toString()?.trim()
            val c = it.contentDescription?.toString()?.trim()
            t == d.toString() || c == d.toString()
        }

    private fun tapNode(n: AccessibilityNodeInfo): Boolean {
        var p: AccessibilityNodeInfo? = n
        while (p != null && !p.isClickable) p = p.parent
        if (p != null && p.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return true
        val r = Rect()
        n.getBoundsInScreen(r)
        val path = Path()
        path.moveTo(r.exactCenterX(), r.exactCenterY())
        return dispatchGesture(
            GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(path, 0, 60)).build(),
            null,
            null,
        )
    }

    /** Wakes the screen, swipes up, taps the PIN digits. Writes what happened to [log]. */
    private fun unlock(pin: String, log: StringBuilder) {
        val km = getSystemService(KEYGUARD_SERVICE) as KeyguardManager
        step(log, "১. ফোন লক ছিল: ${km.isKeyguardLocked}")
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        step(log, "২ক. পদ্ধতি ক (ওয়েক-লক): ${wakeScreen()}")
        Thread.sleep(1200)
        step(log, "২খ. ১.২ সেকেন্ড পরে স্ক্রিন চালু (isInteractive): ${pm.isInteractive}")
        // Method B: open EVOX itself over the lock screen; this also turns the screen on.
        step(log, "২গ. পদ্ধতি খ (EVOX-কে লক-স্ক্রিনের ওপর খোলা): ${bringAppToFront(true)}")
        Thread.sleep(2500)
        step(log, "২ঘ. ৩.৭ সেকেন্ড পরে স্ক্রিন চালু: ${pm.isInteractive}, লক: ${km.isKeyguardLocked}")
        if (!km.isKeyguardLocked) {
            step(log, "৩. ফোন আগে থেকেই খোলা। (লক করে আবার পরীক্ষা করুন।)")
            return
        }
        step(log, "৩. সোয়াইপ-আপ: ${swipeUp()}")
        Thread.sleep(1500)
        var tapped = 0
        for (d in pin) {
            val node = findDigit(d)
            if (node == null) {
                step(log, "৪. ${tapped + 1} নম্বর সংখ্যার বোতাম পাওয়া যায়নি।")
                step(log, "লক-স্ক্রিনে যা দেখা গেছে (শুধু লেখা, PIN নয়):")
                allNodes().filter { !it.text.isNullOrBlank() || !it.contentDescription.isNullOrBlank() }
                    .take(30)
                    .forEach { step(log, " - ${it.text ?: ""} | ${it.contentDescription ?: ""}") }
                return
            }
            tapNode(node)
            tapped++
            Thread.sleep(350)
        }
        step(log, "৪. সংখ্যা চাপা হয়েছে: $tapped টি")
        // Many keypads need an OK / Enter button.
        allNodes().firstOrNull {
            val s = (it.contentDescription ?: it.text)?.toString()?.lowercase() ?: ""
            s == "enter" || s == "ok" || s.contains("confirm") || s.contains("ঠিক")
        }?.let { tapNode(it); step(log, "৫. Enter/OK চাপা হয়েছে") }
        Thread.sleep(1500)
        step(log, "ফলাফল: ফোন এখন লক? ${km.isKeyguardLocked} (false হলে সফল)")
    }

    fun back(): Boolean = performGlobalAction(GLOBAL_ACTION_BACK)
    fun home(): Boolean = performGlobalAction(GLOBAL_ACTION_HOME)
}
