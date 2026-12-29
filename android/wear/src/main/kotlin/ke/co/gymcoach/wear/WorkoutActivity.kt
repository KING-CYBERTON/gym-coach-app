package ke.co.gymcoach.wear

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.google.android.gms.wearable.DataClient
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.Wearable

/**
 * One screen with one button, like the phone's: Start workout, Set done, or
 * I'm ready during the rest. The phone keeps the workout; this only shows it
 * and sends taps.
 */
class WorkoutActivity : Activity(), DataClient.OnDataChangedListener {
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var title: TextView
    private lateinit var detail: TextView
    private lateinit var clock: TextView
    private lateinit var note: TextView
    private lateinit var button: Button

    private var state: WatchState? = null
    private var sentAt = 0L
    private var wasResting = false
    private var waiting = false

    private val tick = object : Runnable {
        override fun run() {
            show()
            if (state?.resting(System.currentTimeMillis()) == true) {
                handler.postDelayed(this, 250)
            }
        }
    }

    private val noAnswer = Runnable {
        waiting = false
        note.text = "Your phone didn't answer. Open Gym Coach on it."
        show()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Room for round screens.
        val edge = (resources.displayMetrics.widthPixels * 0.12).toInt()
        title = text(20f, bold = true)
        detail = text(15f)
        clock = text(40f, bold = true)
        note = text(13f).apply { setTextColor(Color.rgb(255, 196, 120)) }
        button = Button(this).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            isAllCaps = false
            minHeight = dp(52)
            setOnClickListener { tap() }
        }
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(edge, edge, edge, edge)
            minimumHeight = resources.displayMetrics.heightPixels
            for (v in listOf(title, detail, clock, button, note)) {
                addView(
                    v,
                    LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                    ).apply { topMargin = dp(4) },
                )
            }
        }
        setContentView(ScrollView(this).apply { addView(column) })
        show()
    }

    override fun onResume() {
        super.onResume()
        val data = Wearable.getDataClient(this)
        data.addListener(this)
        // The newest state the phone left, for when the watch was asleep.
        data.getDataItems(Uri.parse("wear://*$STATE_PATH")).addOnSuccessListener { items ->
            for (item in items) item.data?.let { take(it) }
            items.release()
        }
        handler.post(tick)
    }

    override fun onPause() {
        Wearable.getDataClient(this).removeListener(this)
        handler.removeCallbacks(tick)
        super.onPause()
    }

    override fun onDataChanged(events: DataEventBuffer) {
        for (e in events) {
            if (e.type == DataEvent.TYPE_CHANGED && e.dataItem.uri.path == STATE_PATH) {
                e.dataItem.data?.let { take(it) }
            }
        }
    }

    private fun take(bytes: ByteArray) {
        val s = WatchState.parse(String(bytes, Charsets.UTF_8)) ?: return
        if (s.sentAt < sentAt) return
        sentAt = s.sentAt
        state = s
        // Only a rest running out on the watch buzzes, not one the phone ended.
        wasResting = s.resting(System.currentTimeMillis())
        if (waiting) {
            waiting = false
            handler.removeCallbacks(noAnswer)
            note.text = ""
        }
        handler.removeCallbacks(tick)
        handler.post(tick)
    }

    private fun tap() {
        val s = state ?: return
        val action = screenFor(s, System.currentTimeMillis()).action ?: return
        waiting = true
        note.text = ""
        show()
        handler.postDelayed(noAnswer, 4_000)
        val bytes = s.command(action).toByteArray(Charsets.UTF_8)
        Wearable.getNodeClient(this).connectedNodes
            .addOnSuccessListener { nodes ->
                if (nodes.isEmpty()) {
                    handler.removeCallbacks(noAnswer)
                    noAnswer.run()
                    note.text = "Your phone isn't connected."
                }
                for (node in nodes) {
                    Wearable.getMessageClient(this).sendMessage(node.id, COMMAND_PATH, bytes)
                }
            }
            .addOnFailureListener {
                handler.removeCallbacks(noAnswer)
                noAnswer.run()
            }
    }

    private fun show() {
        val now = System.currentTimeMillis()
        val screen = screenFor(state, now)
        title.text = screen.title
        detail.text = screen.detail
        detail.visibility = if (screen.detail.isEmpty()) View.GONE else View.VISIBLE
        clock.text = screen.clock ?: ""
        clock.visibility = if (screen.clock == null) View.GONE else View.VISIBLE
        button.text = screen.button ?: ""
        button.visibility = if (screen.button == null) View.GONE else View.VISIBLE
        button.isEnabled = !waiting
        if (screen.keepOn) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        val resting = state?.resting(now) == true
        // The rest ran out here, not because of a tap.
        if (wasResting && !resting && !waiting && state?.kind == "training") buzz()
        wasResting = resting
    }

    private fun buzz() {
        getSystemService(Vibrator::class.java)
            ?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 250, 150, 250), -1))
    }

    private fun text(sp: Float, bold: Boolean = false) = TextView(this).apply {
        setTextSize(TypedValue.COMPLEX_UNIT_SP, sp)
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
}
