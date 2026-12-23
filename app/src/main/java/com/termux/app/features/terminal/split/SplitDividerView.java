package com.termux.app.features.terminal.split;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewGroup;

import androidx.annotation.NonNull;

import com.google.android.material.color.MaterialColors;
import com.termux.R;

/**
 * The divider between the panes of a {@link SplitTerminalLayout}, with a drag handle. Dragging it
 * moves it and sets the sizes of the panes when released, so the sessions are resized only once.
 * Tapping it shows the split screen options.
 *
 * It is drawn as a thin line with a handle in the middle, like the pane borders of terminal
 * multiplexers. The rest of the view is not painted, so the window background shows there, which
 * is the background of the focused terminal. The view is wider than the line to be easy to touch.
 */
@SuppressLint("ViewConstructor")
final class SplitDividerView extends View {

    interface Listener {
        /** Called when the divider was dragged so the first pane has {@code ratio} of the size. */
        void onDividerDragged(float ratio);

        /** Called when the divider was tapped. */
        void onDividerClicked(@NonNull View divider);
    }

    private final Listener mListener;
    private final Paint mLinePaint = new Paint();
    private final Paint mHandlePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF mHandleRect = new RectF();
    private final int mIdleColor;
    private final int mActiveColor;
    private final float mLineThickness;
    private final float mHandleLength;
    private final float mHandleThickness;
    private final float mPressedHandleLength;
    private final float mPressedHandleThickness;
    private final int mTouchSlop;

    private boolean mSideBySide;
    private float mDownRawPosition;
    private boolean mDragging;
    /** Whether a finger is on the divider. Only changes how it is drawn. */
    private boolean mHandlePressed;

    SplitDividerView(@NonNull Context context, @NonNull Listener listener) {
        super(context);
        mListener = listener;
        float density = getResources().getDisplayMetrics().density;
        // The size of the view between the panes, all of which takes touches.
        int size = Math.round(16 * density);
        setMinimumWidth(size);
        setMinimumHeight(size);
        mLineThickness = 2 * density;
        mHandleLength = 48 * density;
        mHandleThickness = 6 * density;
        mPressedHandleLength = 56 * density;
        mPressedHandleThickness = 8 * density;
        mTouchSlop = ViewConfiguration.get(context).getScaledTouchSlop();

        // The outline color is a middle tone in light and dark themes, so the line and the handle
        // stand out from dark and light terminal backgrounds.
        mIdleColor = MaterialColors.getColor(context, com.google.android.material.R.attr.colorOutline, 0xFF909090);
        mActiveColor = MaterialColors.getColor(context, androidx.appcompat.R.attr.colorPrimary, 0xFFFFFFFF);

        setContentDescription(context.getString(R.string.feature_terminal_split_divider));
        setFocusable(false);
    }

    @Override
    protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        super.onSizeChanged(w, h, oldw, oldh);
        // A divider between panes side by side is vertical.
        mSideBySide = h > w;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        int width = getWidth(), height = getHeight();
        float centerX = width / 2f, centerY = height / 2f;

        // The line takes the active color while it is dragged, to show where the panes will meet.
        mLinePaint.setColor(mDragging ? mActiveColor : mIdleColor);
        if (mSideBySide) canvas.drawRect(centerX - mLineThickness / 2, 0, centerX + mLineThickness / 2, height, mLinePaint);
        else canvas.drawRect(0, centerY - mLineThickness / 2, width, centerY + mLineThickness / 2, mLinePaint);

        // The handle grows and takes the active color as soon as it is touched.
        boolean active = mHandlePressed || mDragging;
        float length = active ? mPressedHandleLength : mHandleLength;
        float thickness = active ? mPressedHandleThickness : mHandleThickness;
        if (mSideBySide) {
            mHandleRect.set(centerX - thickness / 2, centerY - length / 2, centerX + thickness / 2, centerY + length / 2);
        } else {
            mHandleRect.set(centerX - length / 2, centerY - thickness / 2, centerX + length / 2, centerY + thickness / 2);
        }
        mHandlePaint.setColor(active ? mActiveColor : mIdleColor);
        canvas.drawRoundRect(mHandleRect, thickness / 2, thickness / 2, mHandlePaint);
    }

    /**
     * Show the handle as pressed while a finger is on the divider. This only follows the touches
     * to draw them; what a touch does is decided in {@link #onTouchEvent}, which is not changed
     * by it. A touch it does not take, like one at the left edge, does not press the handle.
     */
    @Override
    public boolean dispatchTouchEvent(MotionEvent event) {
        boolean handled = super.dispatchTouchEvent(event);
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                setHandlePressed(handled);
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                setHandlePressed(false);
                break;
        }
        return handled;
    }

    private void setHandlePressed(boolean pressed) {
        if (mHandlePressed == pressed) return;
        mHandlePressed = pressed;
        invalidate();
    }

    boolean isHandlePressed() {
        return mHandlePressed;
    }

    @SuppressLint("ClickableViewAccessibility")
    @Override
    public boolean onTouchEvent(MotionEvent event) {
        float rawPosition = mSideBySide ? event.getRawX() : event.getRawY();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                // Leave swipes from the left edge to the drawer, which opens from there. The
                // middle of that edge is excluded from the back gesture for it, see TermuxActivity.
                if (!mSideBySide && event.getX() < 24 * getResources().getDisplayMetrics().density)
                    return false;
                mDownRawPosition = rawPosition;
                mDragging = false;
                getParent().requestDisallowInterceptTouchEvent(true);
                return true;
            case MotionEvent.ACTION_MOVE: {
                float delta = rawPosition - mDownRawPosition;
                if (!mDragging && Math.abs(delta) > mTouchSlop) {
                    mDragging = true;
                    performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
                    invalidate();
                }
                if (mDragging) setDragOffset(delta);
                return true;
            }
            case MotionEvent.ACTION_UP:
                if (mDragging) {
                    float ratio = getRatioForOffset(rawPosition - mDownRawPosition);
                    resetDrag();
                    mListener.onDividerDragged(ratio);
                } else {
                    performClick();
                }
                return true;
            case MotionEvent.ACTION_CANCEL:
                resetDrag();
                return true;
            default:
                return true;
        }
    }

    @Override
    public boolean performClick() {
        super.performClick();
        mListener.onDividerClicked(this);
        return true;
    }

    private void resetDrag() {
        mDragging = false;
        setTranslationX(0);
        setTranslationY(0);
        invalidate();
    }

    /** Move the divider by {@code offset}, kept within the min pane sizes. */
    private void setDragOffset(float offset) {
        ViewGroup parent = (ViewGroup) getParent();
        if (parent == null) return;
        float position = (mSideBySide ? getLeft() : getTop()) + offset;
        float total = mSideBySide ? parent.getWidth() : parent.getHeight();
        float min = total * SplitTerminalLayout.MIN_PANE_FRACTION;
        float max = total - (mSideBySide ? getWidth() : getHeight()) - min;
        position = Math.max(min, Math.min(max, position));
        if (mSideBySide) setTranslationX(position - getLeft());
        else setTranslationY(position - getTop());
    }

    /** Get the size fraction of the first pane if the divider is moved by {@code offset}. */
    private float getRatioForOffset(float offset) {
        ViewGroup parent = (ViewGroup) getParent();
        if (parent == null) return 0.5f;
        float size = mSideBySide ? getWidth() : getHeight();
        float available = (mSideBySide ? parent.getWidth() : parent.getHeight()) - size;
        if (available <= 0) return 0.5f;
        float position = (mSideBySide ? getLeft() : getTop()) + offset;
        return position / available;
    }

}
