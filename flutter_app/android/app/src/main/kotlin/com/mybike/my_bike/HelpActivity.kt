package com.mybike.my_bike

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/** "Are you all right?", over the lock screen. One large button, because hands may be shaking. */
class HelpActivity : Activity() {
    companion object {
        @Volatile var seen = false
            private set
    }

    private val main = Handler(Looper.getMainLooper())
    private lateinit var title: TextView
    private lateinit var number: TextView
    private lateinit var about: TextView
    private lateinit var fine: Button
    private lateinit var other: Button
    private val look = object : Runnable {
        override fun run() {
            draw()
            main.postDelayed(this, 250)
        }
    }

    private fun dp(n: Int) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, n.toFloat(), resources.displayMetrics).toInt()
    private fun word(id: String, english: String) = CrashHelp.word(this, id, english)

    private fun text(size: Float, bold: Boolean) = TextView(this).apply {
        setTextColor(Color.WHITE)
        textSize = size
        gravity = Gravity.CENTER
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

    private fun button(back: Int, ink: Int, high: Int) = Button(this).apply {
        isAllCaps = false
        textSize = 21f
        typeface = Typeface.DEFAULT_BOLD
        stateListAnimator = null
        setTextColor(ink)
        minimumHeight = dp(high)
        background = GradientDrawable().apply { cornerRadius = dp(32).toFloat(); setColor(back); if (back == Color.TRANSPARENT) setStroke(dp(2), ink) }
        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(14) }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        title = text(30f, true)
        number = text(112f, true).apply { includeFontPadding = false }
        about = text(18f, false).apply { setPadding(0, dp(10), 0, dp(10)) }
        fine = button(Color.WHITE, Color.rgb(122, 16, 8), 96)
        other = button(Color.TRANSPARENT, Color.WHITE, 60)
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(24), dp(40), dp(24), dp(32))
            for (v in listOf(title, number, about, fine, other)) addView(v)
        }
        setContentView(ScrollView(this).apply {
            isFillViewport = true
            fitsSystemWindows = true
            setBackgroundColor(Color.rgb(166, 24, 12))
            addView(col)
        })
        fine.setOnClickListener {
            if (CrashHelp.step != CrashHelp.Step.OVER) CrashHelp.fine(this)
            finish()
        }
        other.setOnClickListener {
            if (CrashHelp.step == CrashHelp.Step.COUNTING) CrashHelp.call(this)
            else try { startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", "112", null))) } catch (_: Exception) { }
            draw()
        }
    }

    override fun onResume() {
        super.onResume()
        seen = true
        main.post(look)
    }

    override fun onPause() {
        seen = false
        main.removeCallbacks(look)
        super.onPause()
    }

    private fun draw() {
        val counting = CrashHelp.step == CrashHelp.Step.COUNTING
        number.visibility = if (counting) View.VISIBLE else View.GONE
        number.text = "${CrashHelp.left}"
        when (CrashHelp.step) {
            CrashHelp.Step.COUNTING -> {
                title.text = word("ask", "Are you all right?")
                about.text = if (CrashHelp.test) word("only", "Only a test. Nobody is called.") else word("who", "Then your family is called and gets the place.")
            }
            CrashHelp.Step.TELLING -> {
                title.text = word("telling", "Telling your family")
                about.text = word("stay", "Tap here if you are fine.")
            }
            CrashHelp.Step.TOLD -> {
                title.text = word("told", "Your family has been told")
                about.text = word("stay", "Tap here if you are fine.")
            }
            // The countdown ran out in a test. "I am fine", also in the notification, closes this.
            else -> if (CrashHelp.test && CrashHelp.left == 0) {
                title.text = word("tested", "It works")
                about.text = word("testedD", "After a real crash your family would have been called now.")
            } else {
                finish()
                return
            }
        }
        val over = CrashHelp.step == CrashHelp.Step.OVER
        fine.text = if (over) word("close", "Close") else word("fine", "I am fine")
        other.text = if (counting) word("now", "Call for help now") else word("112", "Call 112")
        other.visibility = if (over || (counting && CrashHelp.test)) View.GONE else View.VISIBLE
    }
}
