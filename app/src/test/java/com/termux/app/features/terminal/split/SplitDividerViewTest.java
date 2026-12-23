package com.termux.app.features.terminal.split;

import android.content.Context;
import android.view.MotionEvent;
import android.view.View;

import androidx.annotation.NonNull;

import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

/** The touches of the divider: what they do must stay the same however the divider is drawn. */
@RunWith(RobolectricTestRunner.class)
@Config(qualifiers = "port")
public class SplitDividerViewTest {

    private static final int WIDTH = 1000;
    private static final int HEIGHT = 2000;

    private final Context mContext = RuntimeEnvironment.getApplication();

    private SplitDividerView mDivider;
    private int mClicks;
    private int mDrags;
    private float mDraggedRatio;

    @Before
    public void setUp() {
        mDivider = new SplitDividerView(mContext, new SplitDividerView.Listener() {
            @Override
            public void onDividerDragged(float ratio) {
                mDrags++;
                mDraggedRatio = ratio;
            }

            @Override
            public void onDividerClicked(@NonNull View divider) {
                mClicks++;
            }
        });
        SplitTerminalLayout layout = new SplitTerminalLayout(mContext);
        layout.addView(new View(mContext));
        layout.onFinishInflate();
        layout.measure(View.MeasureSpec.makeMeasureSpec(WIDTH, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(HEIGHT, View.MeasureSpec.EXACTLY));
        layout.layout(0, 0, WIDTH, HEIGHT);
        layout.split(new View(mContext), mDivider);
    }

    private boolean touch(int action, float x, float y) {
        MotionEvent event = MotionEvent.obtain(0, 0, action, x, y, 0);
        try {
            return mDivider.dispatchTouchEvent(event);
        } finally {
            event.recycle();
        }
    }

    @Test
    public void testTheDividerIsBetweenThePanesOverTheWholeWidth() {
        // 16dp, with the panes sharing the rest equally.
        assertEquals(WIDTH, mDivider.getWidth());
        assertEquals(16, mDivider.getHeight());
        assertEquals(992, mDivider.getTop());
    }

    @Test
    public void testATouchAtTheLeftEdgeIsLeftToTheDrawer() {
        assertFalse(touch(MotionEvent.ACTION_DOWN, 23, 8));
        assertFalse(mDivider.isHandlePressed());
        assertEquals(0, mClicks);
        assertEquals(0, mDrags);
    }

    @Test
    public void testATapPressesTheHandleAndShowsTheOptions() {
        assertTrue(touch(MotionEvent.ACTION_DOWN, 24, 8));
        assertTrue(mDivider.isHandlePressed());
        assertTrue(touch(MotionEvent.ACTION_UP, 24, 8));
        assertFalse(mDivider.isHandlePressed());
        assertEquals(1, mClicks);
        assertEquals(0, mDrags);
    }

    @Test
    public void testADragMovesTheDividerAndSetsTheRatioWhenReleased() {
        assertTrue(touch(MotionEvent.ACTION_DOWN, 500, 8));
        assertTrue(touch(MotionEvent.ACTION_MOVE, 500, 208));
        assertTrue(mDivider.isHandlePressed());
        assertEquals(200f, mDivider.getTranslationY(), 0.01f);
        assertEquals(0, mDrags);

        assertTrue(touch(MotionEvent.ACTION_UP, 500, 208));
        assertFalse(mDivider.isHandlePressed());
        assertEquals(0f, mDivider.getTranslationY(), 0.01f);
        assertEquals(1, mDrags);
        assertEquals(0, mClicks);
        // The first pane had 992 of the 1984 pixels of the panes, and gets 200 more.
        assertEquals(1192f / 1984f, mDraggedRatio, 0.0001f);
    }

    @Test
    public void testACancelledDragChangesNothing() {
        assertTrue(touch(MotionEvent.ACTION_DOWN, 500, 8));
        assertTrue(touch(MotionEvent.ACTION_MOVE, 500, 208));
        assertTrue(touch(MotionEvent.ACTION_CANCEL, 500, 208));
        assertFalse(mDivider.isHandlePressed());
        assertEquals(0f, mDivider.getTranslationY(), 0.01f);
        assertEquals(0, mDrags);
        assertEquals(0, mClicks);
    }

}
