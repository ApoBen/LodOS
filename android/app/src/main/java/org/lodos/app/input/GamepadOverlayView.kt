// SPDX-License-Identifier: GPL-3.0-or-later
package org.lodos.app.input

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.view.MotionEvent
import android.view.View
import kotlin.math.hypot

/** Lightweight touch gamepad; coordinates are normalized so the same layout works portrait and landscape. */
class GamepadOverlayView(context: Context, private val layout: GamepadLayout = GamepadLayout.XBOX, private val changed: (GamepadState) -> Unit) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val fingers = mutableMapOf<Int, String>()
    private val pressed = mutableSetOf<String>()
    private var stickX = 0f; private var stickY = 0f; private var rightX = 0f; private var rightY = 0f
    var opacity = .68f
    private val points = mapOf("a" to Pair(.88f,.72f), "b" to Pair(.95f,.59f), "x" to Pair(.81f,.59f), "y" to Pair(.88f,.46f), "lb" to Pair(.18f,.16f), "lt" to Pair(.38f,.16f), "rb" to Pair(.82f,.16f), "rt" to Pair(.62f,.16f), "start" to Pair(.58f,.88f), "back" to Pair(.42f,.88f), "up" to Pair(.13f,.52f), "down" to Pair(.13f,.78f), "left" to Pair(.07f,.65f), "right" to Pair(.19f,.65f))
    override fun onDraw(c: Canvas) {
        val r = width.coerceAtMost(height) * .065f
        paint.color = Color.WHITE; paint.alpha = (opacity * 255).toInt(); paint.style = Paint.Style.FILL
        points.forEach { (name,p) -> c.drawCircle(width*p.first,height*p.second,r,paint); paint.color = Color.BLACK; paint.textSize = r*.55f; c.drawText(layout.buttons[name] ?: name.uppercase(),width*p.first-r*.55f,height*p.second+r*.18f,paint); paint.color=Color.WHITE }
        paint.style = Paint.Style.STROKE; paint.strokeWidth = 4f
        c.drawCircle(width*.15f,height*.70f,r*1.7f,paint); c.drawCircle(width*.15f+stickX*r,height*.70f+stickY*r,r*.72f,paint)
        c.drawCircle(width*.70f,height*.78f,r*1.7f,paint); c.drawCircle(width*.70f+rightX*r,height*.78f+rightY*r,r*.72f,paint)
    }
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val idx=e.actionIndex; val id=e.getPointerId(idx); val x=e.getX(idx); val y=e.getY(idx)
        when(e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                val p=points.entries.minByOrNull { (_,v)->hypot(x-width*v.first,y-height*v.second) }
                if(p!=null && hypot(x-width*p.value.first,y-height*p.value.second)<width.coerceAtMost(height)*.11f) { fingers[id]=p.key; pressed.add(p.key) }
                else if(x < width*.32f) fingers[id]="stick"
                else if(x > width*.62f && y > height*.65f) fingers[id]="rstick"
            }
            MotionEvent.ACTION_MOVE -> for(i in 0 until e.pointerCount) fingers[e.getPointerId(i)]?.let { if(it=="stick") { stickX=((e.getX(i)/width-.15f)/.11f).coerceIn(-1f,1f); stickY=((e.getY(i)/height-.70f)/.11f).coerceIn(-1f,1f) } else if(it=="rstick") { rightX=((e.getX(i)/width-.70f)/.11f).coerceIn(-1f,1f); rightY=((e.getY(i)/height-.78f)/.11f).coerceIn(-1f,1f) } }
            MotionEvent.ACTION_CANCEL -> { fingers.clear(); pressed.clear(); stickX=0f; stickY=0f; rightX=0f; rightY=0f }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> { fingers.remove(id)?.let { pressed.remove(it) }; if(fingers.values.none{it=="stick"}) { stickX=0f; stickY=0f }; if(fingers.values.none{it=="rstick"}) { rightX=0f; rightY=0f } }
        }
        changed(GamepadState(lx=stickX,ly=-stickY,rx=rightX,ry=-rightY,lt=if("lt" in pressed)1f else 0f,rt=if("rt" in pressed)1f else 0f,buttons=pressed.toSet())); invalidate(); return true
    }
}
