package ke.co.gymcoach.wear

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WatchStateTest {
    private val training = """
        {"v":1,"kind":"training","workoutId":"2026-12-22-samuel","setsDone":3,
         "title":"Squat","detail":"Set 2 of 3 · 20 kg","restUntil":null,"sentAt":5}
    """.trimIndent()

    @Test
    fun readsWhatThePhoneSends() {
        val s = WatchState.parse(training)!!
        assertEquals("training", s.kind)
        assertEquals("Squat", s.title)
        assertEquals(3, s.setsDone)
        assertNull(s.restUntil)
    }

    @Test
    fun badDataShowsTheOpenThePhoneScreen() {
        assertNull(WatchState.parse("not json"))
        assertEquals("Open Gym Coach on your phone.", screenFor(null, 0).detail)
    }

    @Test
    fun setDoneWhenNotResting() {
        val screen = screenFor(WatchState.parse(training), 1_000)
        assertEquals("Set done", screen.button)
        assertEquals("setDone", screen.action)
        assertNull(screen.clock)
    }

    @Test
    fun restCountsDownThenOffersTheNextSet() {
        val s = WatchState.parse(training)!!.copy(restUntil = 60_000)
        val resting = screenFor(s, 15_000)
        assertEquals("0:45", resting.clock)
        assertEquals("endRest", resting.action)
        assertEquals("Next: Set 2 of 3 · 20 kg", resting.detail)
        assertEquals("setDone", screenFor(s, 60_000).action)
    }

    @Test
    fun clockRoundsUp() {
        assertEquals("1:05", restClock(64_100))
        assertEquals("0:01", restClock(1))
        assertEquals("0:00", restClock(-5))
    }

    @Test
    fun commandSaysWhichScreenItCameFrom() {
        val j = JSONObject(WatchState.parse(training)!!.command("setDone"))
        assertEquals("setDone", j.getString("action"))
        assertEquals("2026-12-22-samuel", j.getString("workoutId"))
        assertEquals(3, j.getInt("setsDone"))
    }

    @Test
    fun readyAndFinished() {
        val ready = WatchState.parse("""{"kind":"ready","title":"Day A"}""")
        assertEquals("start", screenFor(ready, 0).action)
        val done = WatchState.parse("""{"kind":"finished","title":"Done for today","detail":"9 sets"}""")
        assertNull(screenFor(done, 0).button)
    }
}
