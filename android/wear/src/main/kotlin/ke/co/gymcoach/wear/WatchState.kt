package ke.co.gymcoach.wear

import org.json.JSONObject

// Shared with the phone app's android/app MainActivity.
const val STATE_PATH = "/gym-coach/workout"
const val COMMAND_PATH = "/gym-coach/command"

/** What the phone says, from lib/watch_link.dart in the phone app. */
data class WatchState(
    val kind: String,
    val title: String,
    val detail: String,
    val workoutId: String?,
    val setsDone: Int,
    val restUntil: Long?,
    val sentAt: Long,
) {
    fun resting(now: Long) = restUntil != null && restUntil > now

    /** The tap to send to the phone for [action]. */
    fun command(action: String): String =
        JSONObject().apply {
            put("action", action)
            if (workoutId != null) put("workoutId", workoutId)
            put("setsDone", setsDone)
        }.toString()

    companion object {
        fun parse(json: String): WatchState? = try {
            val j = JSONObject(json)
            WatchState(
                kind = j.optString("kind", "none"),
                title = j.optString("title", ""),
                detail = j.optString("detail", ""),
                workoutId = if (j.isNull("workoutId")) null else j.optString("workoutId"),
                setsDone = j.optInt("setsDone", 0),
                restUntil = if (j.isNull("restUntil")) null else j.optLong("restUntil"),
                sentAt = j.optLong("sentAt", 0),
            )
        } catch (e: org.json.JSONException) {
            null
        }
    }
}

/** What the watch shows. [action] is what its one button sends. */
data class Screen(
    val title: String,
    val detail: String,
    val clock: String? = null,
    val button: String? = null,
    val action: String? = null,
    val keepOn: Boolean = false,
)

fun screenFor(state: WatchState?, now: Long): Screen = when {
    state == null -> Screen("Gym Coach", "Open Gym Coach on your phone.")
    state.kind == "ready" ->
        Screen("Today", state.title, button = "Start workout", action = "start")
    state.kind == "training" && state.resting(now) -> Screen(
        state.title,
        "Next: ${state.detail}",
        clock = restClock(state.restUntil!! - now),
        button = "I'm ready",
        action = "endRest",
        keepOn = true,
    )
    state.kind == "training" -> Screen(
        state.title,
        state.detail,
        button = "Set done",
        action = "setDone",
        keepOn = true,
    )
    else -> Screen(state.title, state.detail)
}

/** "1:05", rounded up like the phone's rest clock. */
fun restClock(leftMs: Long): String {
    val seconds = ((leftMs + 999) / 1000).coerceAtLeast(0)
    return "%d:%02d".format(seconds / 60, seconds % 60)
}
