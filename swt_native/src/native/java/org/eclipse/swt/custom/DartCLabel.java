/**
 * ****************************************************************************
 *  Copyright (c) 2000, 2018 IBM Corporation and others.
 *
 *  This program and the accompanying materials
 *  are made available under the terms of the Eclipse Public License 2.0
 *  which accompanies this distribution, and is available at
 *  https://www.eclipse.org/legal/epl-2.0/
 *
 *  SPDX-License-Identifier: EPL-2.0
 *
 *  Contributors:
 *      IBM Corporation - initial API and implementation
 * *****************************************************************************
 */
package org.eclipse.swt.custom;

import java.util.Arrays;
import org.eclipse.swt.*;
import org.eclipse.swt.accessibility.*;
import org.eclipse.swt.events.*;
import org.eclipse.swt.graphics.*;
import org.eclipse.swt.widgets.*;
import java.util.Objects;
import dev.equo.swt.*;

/**
 *  A Label which supports aligned text and/or an image and different border styles.
 *  <p>
 *  If there is not enough space a CLabel uses the following strategy to fit the
 *  information into the available space:
 *  <pre>
 *  		ignores the indent in left align mode
 *  		ignores the image and the gap
 *  		shortens the text by replacing the center portion of the label with an ellipsis
 *  		shortens the text by removing the center portion of the label
 *  </pre>
 *  <dl>
 *  <dt><b>Styles:</b>
 *  <dd>LEFT, RIGHT, CENTER, SHADOW_IN, SHADOW_OUT, SHADOW_NONE</dd>
 *  <dt><b>Events:</b>
 *  <dd>(NONE)</dd>
 *  </dl>
 *
 * <p>
 *  This class may be subclassed for the purpose of overriding the default string
 *  shortening algorithm that is implemented in method <code>shortenText()</code>.
 *  </p>
 *
 *  @see <a href="https://eclipse.dev/eclipse/swt/examples.html">SWT Example: CustomControlExample</a>
 *  @see <a href="https://eclipse.dev/eclipse/swt/">Sample code and further information</a>
 *  @see CLabel#shortenText(GC, String, int)
 */
public class DartCLabel extends DartCanvas implements ICLabel {

    /**
     * Gap between icon and text
     */
    private static final int GAP = 5;

    /**
     * Left and right margins
     */
    public static final int DEFAULT_MARGIN = 3;

    /**
     * a string inserted in the middle of text that has been shortened
     */
    //$NON-NLS-1$ // could use the ellipsis glyph on some platforms "\u2026"
    private static final String ELLIPSIS = "...";

    /**
     * the alignment. Either CENTER, RIGHT, LEFT. Default is LEFT
     */
    int align = SWT.LEFT;

    int leftMargin = DEFAULT_MARGIN;

    int topMargin = DEFAULT_MARGIN;

    int rightMargin = DEFAULT_MARGIN;

    int bottomMargin = DEFAULT_MARGIN;

    /**
     * the current text
     */
    String text;

    /**
     * the current icon
     */
    Image image;

    // The tooltip is used for two purposes - the application can set
    // a tooltip or the tooltip can be used to display the full text when the
    // the text has been truncated due to the label being too short.
    // The appToolTip stores the tooltip set by the application.  Control.tooltiptext
    // contains whatever tooltip is currently being displayed.
    String appToolTipText;

    boolean ignoreDispose;

    Image backgroundImage;

    Color[] gradientColors;

    int[] gradientPercents;

    boolean gradientVertical;

    Color background;

    private static int DRAW_FLAGS = SWT.DRAW_MNEMONIC | SWT.DRAW_TAB | SWT.DRAW_TRANSPARENT | SWT.DRAW_DELIMITER;

    /**
     * Constructs a new instance of this class given its parent
     * and a style value describing its behavior and appearance.
     * <p>
     * The style value is either one of the style constants defined in
     * class <code>SWT</code> which is applicable to instances of this
     * class, or must be built by <em>bitwise OR</em>'ing together
     * (that is, using the <code>int</code> "|" operator) two or more
     * of those <code>SWT</code> style constants. The class description
     * lists the style constants that are applicable to the class.
     * Style bits are also inherited from superclasses.
     * </p>
     *
     * @param parent a widget which will be the parent of the new instance (cannot be null)
     * @param style the style of widget to construct
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the parent is null</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the parent</li>
     * </ul>
     *
     * @see SWT#LEFT
     * @see SWT#RIGHT
     * @see SWT#CENTER
     * @see SWT#SHADOW_IN
     * @see SWT#SHADOW_OUT
     * @see SWT#SHADOW_NONE
     * @see #getStyle()
     */
    public DartCLabel(Composite parent, int style, CLabel api) {
        super(parent, checkStyle(style), api);
        if ((style & (SWT.CENTER | SWT.RIGHT)) == 0)
            style |= SWT.LEFT;
        if ((style & SWT.CENTER) != 0)
            align = SWT.CENTER;
        if ((style & SWT.RIGHT) != 0)
            align = SWT.RIGHT;
        if ((style & SWT.LEFT) != 0)
            align = SWT.LEFT;
        this.background = new Color(0, 0, 0, 0);
        addTraverseListener(event -> {
            if (event.detail == SWT.TRAVERSE_MNEMONIC) {
                onMnemonic(event);
            }
        });
        addListener(SWT.Dispose, this::onDispose);
        CLabelHelper.install(this);
        initAccessible();
    }

    /**
     * Check the style bits to ensure that no invalid styles are applied.
     */
    private static int checkStyle(int style) {
        if ((style & SWT.BORDER) != 0)
            style |= SWT.SHADOW_IN;
        int mask = SWT.SHADOW_IN | SWT.SHADOW_OUT | SWT.SHADOW_NONE | SWT.LEFT_TO_RIGHT | SWT.RIGHT_TO_LEFT;
        style = style & mask;
        return style |= SWT.NO_FOCUS | SWT.DOUBLE_BUFFERED;
    }

    @Override
    public Point computeSize(int wHint, int hHint, boolean changed) {
        checkWidget();
        return Sizes.computeSize(this, wHint, hHint, changed);
    }

    /*
 * Return the lowercase of the first non-'&' character following
 * an '&' character in the given string. If there are no '&'
 * characters in the given string, return '\0'.
 */
    char _findMnemonic(String string) {
        if (string == null)
            return '\0';
        int index = 0;
        int length = string.length();
        do {
            while (index < length && string.charAt(index) != '&') index++;
            if (++index >= length)
                return '\0';
            if (string.charAt(index) != '&')
                return Character.toLowerCase(string.charAt(index));
            index++;
        } while (index < length);
        return '\0';
    }

    /**
     * Returns the horizontal alignment.
     * The alignment style (LEFT, CENTER or RIGHT) is returned.
     *
     * @return SWT.LEFT, SWT.RIGHT or SWT.CENTER
     */
    public int getAlignment() {
        /*
	 * This call is intentionally commented out, to allow this getter method to be
	 * called from a thread which is different from one that created the widget.
	 */
        //checkWidget();
        return align;
    }

    /**
     * Return the CLabel's bottom margin.
     *
     * @return the bottom margin of the label
     *
     * @since 3.6
     */
    public int getBottomMargin() {
        /*
	 * This call is intentionally commented out, to allow this getter method to be
	 * called from a thread which is different from one that created the widget.
	 */
        //checkWidget();
        return bottomMargin;
    }

    /**
     * Return the CLabel's image or <code>null</code>.
     *
     * @return the image of the label or null
     */
    public Image getImage() {
        /*
	 * This call is intentionally commented out, to allow this getter method to be
	 * called from a thread which is different from one that created the widget.
	 */
        //checkWidget();
        return image;
    }

    /**
     * Return the CLabel's left margin.
     *
     * @return the left margin of the label
     *
     * @since 3.6
     */
    public int getLeftMargin() {
        /*
	 * This call is intentionally commented out, to allow this getter method to be
	 * called from a thread which is different from one that created the widget.
	 */
        //checkWidget();
        return leftMargin;
    }

    /**
     * Return the CLabel's right margin.
     *
     * @return the right margin of the label
     *
     * @since 3.6
     */
    public int getRightMargin() {
        /*
	 * This call is intentionally commented out, to allow this getter method to be
	 * called from a thread which is different from one that created the widget.
	 */
        //checkWidget();
        return rightMargin;
    }

    @Override
    public int getStyle() {
        int style = super.getStyle();
        switch(align) {
            case SWT.RIGHT:
                style |= SWT.RIGHT;
                break;
            case SWT.CENTER:
                style |= SWT.CENTER;
                break;
            case SWT.LEFT:
                style |= SWT.LEFT;
                break;
        }
        return style;
    }

    /**
     * Return the Label's text.
     *
     * @return the text of the label or null
     */
    public String getText() {
        /*
	 * This call is intentionally commented out, to allow this getter method to be
	 * called from a thread which is different from one that created the widget.
	 */
        //checkWidget();
        return text;
    }

    @Override
    public String getToolTipText() {
        checkWidget();
        return appToolTipText;
    }

    /**
     * Return the CLabel's top margin.
     *
     * @return the top margin of the label
     *
     * @since 3.6
     */
    public int getTopMargin() {
        /*
	 * This call is intentionally commented out, to allow this getter method to be
	 * called from a thread which is different from one that created the widget.
	 */
        //checkWidget();
        return topMargin;
    }

    private void initAccessible() {
        Accessible accessible = getAccessible();
        accessible.addAccessibleListener(new AccessibleAdapter() {

            @Override
            public void getName(AccessibleEvent e) {
                e.result = getText();
            }

            @Override
            public void getHelp(AccessibleEvent e) {
                e.result = getToolTipText();
            }

            @Override
            public void getKeyboardShortcut(AccessibleEvent e) {
                char mnemonic = _findMnemonic(DartCLabel.this.text);
                if (mnemonic != '\0') {
                    //$NON-NLS-1$
                    e.result = "Alt+" + mnemonic;
                }
            }
        });
        accessible.addAccessibleControlListener(new AccessibleControlAdapter() {

            @Override
            public void getChildAtPoint(AccessibleControlEvent e) {
                e.childID = ACC.CHILDID_SELF;
            }

            @Override
            public void getLocation(AccessibleControlEvent e) {
                Rectangle rect = getDisplay().map(getParent(), null, getBounds());
                e.x = rect.x;
                e.y = rect.y;
                e.width = rect.width;
                e.height = rect.height;
            }

            @Override
            public void getChildCount(AccessibleControlEvent e) {
                e.detail = 0;
            }

            @Override
            public void getRole(AccessibleControlEvent e) {
                e.detail = ACC.ROLE_LABEL;
            }

            @Override
            public void getState(AccessibleControlEvent e) {
                e.detail = ACC.STATE_READONLY;
            }
        });
    }

    void onDispose(Event event) {
        /* make this handler run after other dispose listeners */
        if (ignoreDispose) {
            ignoreDispose = false;
            return;
        }
        ignoreDispose = true;
        notifyListeners(event.type, event);
        event.type = SWT.NONE;
        gradientColors = null;
        getValue().markDirty(VCLabel.GRADIENT_COLORS);
        gradientPercents = null;
        getValue().markDirty(VCLabel.GRADIENT_PERCENTS);
        backgroundImage = null;
        getValue().markDirty(VCLabel.BACKGROUND_IMAGE);
        text = null;
        getValue().markDirty(VCLabel.TEXT);
        image = null;
        getValue().markDirty(VCLabel.IMAGE);
        appToolTipText = null;
        getValue().markDirty(VCLabel.TOOL_TIP_TEXT);
    }

    void onMnemonic(TraverseEvent event) {
        char mnemonic = _findMnemonic(text);
        if (mnemonic == '\0')
            return;
        if (Character.toLowerCase(event.character) != mnemonic)
            return;
        Composite control = this.getParent();
        while (control != null) {
            Control[] children = control.getChildren();
            int index = 0;
            while (index < children.length) {
                if (children[index] == this.getApi())
                    break;
                index++;
            }
            index++;
            if (index < children.length) {
                if (children[index].setFocus()) {
                    event.doit = true;
                    event.detail = SWT.TRAVERSE_NONE;
                }
            }
            control = control.getParent();
        }
    }

    /**
     * Set the horizontal alignment of the CLabel.
     * Use the values LEFT, CENTER and RIGHT to align image and text within the available space.
     *
     * @param align the alignment style of LEFT, RIGHT or CENTER
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     *    <li>ERROR_INVALID_ARGUMENT - if the value of align is not one of SWT.LEFT, SWT.RIGHT or SWT.CENTER</li>
     * </ul>
     */
    public void setAlignment(int align) {
        checkWidget();
        int wasStyle = getValue().getStyle();
        if (this.align != align) {
            getValue().markDirty(VCLabel.ALIGNMENT);
        }
        if (align != SWT.LEFT && align != SWT.RIGHT && align != SWT.CENTER) {
            SWT.error(SWT.ERROR_INVALID_ARGUMENT);
        }
        if (this.align != align) {
            this.align = align;
            redraw();
        }
        dev.equo.swt.ChangeMarks.ifChanged(this, org.eclipse.swt.widgets.VWidget.STYLE, wasStyle, self -> self.getValue().getStyle());
    }

    @Override
    public void setBackground(Color color) {
        Color wasBackground = dev.equo.swt.ChangeMarks.read(this, self -> self.getValue().getBackground());
        Image wasBackgroundImage = dev.equo.swt.ChangeMarks.read(this, self -> self.getValue().getBackgroundImage());
        int[] wasGradientPercents = dev.equo.swt.ChangeMarks.read(this, self -> self.getValue().getGradientPercents());
        wasGradientPercents = dev.equo.swt.ChangeMarks.copy(wasGradientPercents);
        Color[] wasGradientColors = dev.equo.swt.ChangeMarks.read(this, self -> self.getValue().getGradientColors());
        wasGradientColors = dev.equo.swt.ChangeMarks.copy(wasGradientColors);
        super.setBackground(color);
        // Are these settings the same as before?
        if (backgroundImage == null && gradientColors == null && gradientPercents == null) {
            if (color == null) {
                if (background == null) {
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_COLORS, wasGradientColors, self -> self.getValue().getGradientColors());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_PERCENTS, wasGradientPercents, self -> self.getValue().getGradientPercents());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND_IMAGE, wasBackgroundImage, self -> self.getValue().getBackgroundImage());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND, wasBackground, self -> self.getValue().getBackground());
                    return;
                }
            } else {
                if (color.equals(background)) {
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_COLORS, wasGradientColors, self -> self.getValue().getGradientColors());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_PERCENTS, wasGradientPercents, self -> self.getValue().getGradientPercents());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND_IMAGE, wasBackgroundImage, self -> self.getValue().getBackgroundImage());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND, wasBackground, self -> self.getValue().getBackground());
                    return;
                }
            }
        }
        background = color;
        backgroundImage = null;
        gradientColors = null;
        gradientPercents = null;
        redraw();
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_COLORS, wasGradientColors, self -> self.getValue().getGradientColors());
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_PERCENTS, wasGradientPercents, self -> self.getValue().getGradientPercents());
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND_IMAGE, wasBackgroundImage, self -> self.getValue().getBackgroundImage());
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND, wasBackground, self -> self.getValue().getBackground());
    }

    /**
     *  Specify a gradient of colours to be drawn in the background of the CLabel.
     *  <p>For example, to draw a gradient that varies from dark blue to blue and then to
     *  white and stays white for the right half of the label, use the following call
     *  to setBackground:</p>
     *  <pre>
     * 	clabel.setBackground(new Color[]{display.getSystemColor(SWT.COLOR_DARK_BLUE),
     * 		                           display.getSystemColor(SWT.COLOR_BLUE),
     * 		                           display.getSystemColor(SWT.COLOR_WHITE),
     * 		                           display.getSystemColor(SWT.COLOR_WHITE)},
     * 		               new int[] {25, 50, 100});
     *  </pre>
     *
     *  @param colors an array of Color that specifies the colors to appear in the gradient
     *                in order of appearance from left to right;  The value <code>null</code>
     *                clears the background gradient; the value <code>null</code> can be used
     *                inside the array of Color to specify the background color.
     *  @param percents an array of integers between 0 and 100 specifying the percent of the width
     *                  of the widget at which the color should change; the size of the percents
     *                  array must be one less than the size of the colors array.
     *
     *  @exception SWTException <ul>
     *     <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *     <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     *     <li>ERROR_INVALID_ARGUMENT - if the values of colors and percents are not consistent</li>
     *  </ul>
     */
    public void setBackground(Color[] colors, int[] percents) {
        setBackground(colors, percents, false);
    }

    /**
     *  Specify a gradient of colours to be drawn in the background of the CLabel.
     *  <p>For example, to draw a gradient that varies from dark blue to white in the vertical,
     *  direction use the following call
     *  to setBackground:</p>
     *  <pre>
     * 	clabel.setBackground(new Color[]{display.getSystemColor(SWT.COLOR_DARK_BLUE),
     * 		                           display.getSystemColor(SWT.COLOR_WHITE)},
     * 		                 new int[] {100}, true);
     *  </pre>
     *
     *  @param colors an array of Color that specifies the colors to appear in the gradient
     *                in order of appearance from left/top to right/bottom;  The value <code>null</code>
     *                clears the background gradient; the value <code>null</code> can be used
     *                inside the array of Color to specify the background color.
     *  @param percents an array of integers between 0 and 100 specifying the percent of the width/height
     *                  of the widget at which the color should change; the size of the percents
     *                  array must be one less than the size of the colors array.
     *  @param vertical indicate the direction of the gradient.  True is vertical and false is horizontal.
     *
     *  @exception SWTException <ul>
     *     <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *     <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     *     <li>ERROR_INVALID_ARGUMENT - if the values of colors and percents are not consistent</li>
     *  </ul>
     *
     *  @since 3.0
     */
    public void setBackground(Color[] colors, int[] percents, boolean vertical) {
        checkWidget();
        boolean wasGradientVertical = getValue().getGradientVertical();
        int[] wasGradientPercents = getValue().getGradientPercents();
        wasGradientPercents = dev.equo.swt.ChangeMarks.copy(wasGradientPercents);
        Color[] wasGradientColors = getValue().getGradientColors();
        wasGradientColors = dev.equo.swt.ChangeMarks.copy(wasGradientColors);
        Image wasBackgroundImage = getValue().getBackgroundImage();
        if (colors != null) {
            if (percents == null || percents.length != colors.length - 1) {
                SWT.error(SWT.ERROR_INVALID_ARGUMENT);
            }
            if (getDisplay().getDepth() < 15) {
                // Don't use gradients on low color displays
                colors = new Color[] { colors[colors.length - 1] };
                percents = new int[] {};
            }
            for (int i = 0; i < percents.length; i++) {
                if (percents[i] < 0 || percents[i] > 100) {
                    SWT.error(SWT.ERROR_INVALID_ARGUMENT);
                }
                if (i > 0 && percents[i] < percents[i - 1]) {
                    SWT.error(SWT.ERROR_INVALID_ARGUMENT);
                }
            }
        }
        // Are these settings the same as before?
        final Color background = getBackground();
        if (backgroundImage == null) {
            if ((gradientColors != null) && (colors != null) && (gradientColors.length == colors.length)) {
                boolean same = false;
                for (int i = 0; i < gradientColors.length; i++) {
                    same = (gradientColors[i] == colors[i]) || ((gradientColors[i] == null) && (colors[i] == background)) || ((gradientColors[i] == background) && (colors[i] == null));
                    if (!same)
                        break;
                }
                if (same) {
                    for (int i = 0; i < gradientPercents.length; i++) {
                        same = gradientPercents[i] == percents[i];
                        if (!same)
                            break;
                    }
                }
                if (same && this.gradientVertical == vertical) {
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND_IMAGE, wasBackgroundImage, self -> self.getValue().getBackgroundImage());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_COLORS, wasGradientColors, self -> self.getValue().getGradientColors());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_PERCENTS, wasGradientPercents, self -> self.getValue().getGradientPercents());
                    dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_VERTICAL, wasGradientVertical, self -> self.getValue().getGradientVertical());
                    return;
                }
            }
        } else {
            backgroundImage = null;
        }
        // Store the new settings
        if (colors == null) {
            gradientColors = null;
            gradientPercents = null;
            gradientVertical = false;
        } else {
            gradientColors = new Color[colors.length];
            for (int i = 0; i < colors.length; ++i) gradientColors[i] = (colors[i] != null) ? colors[i] : background;
            gradientPercents = new int[percents.length];
            for (int i = 0; i < percents.length; ++i) gradientPercents[i] = percents[i];
            gradientVertical = vertical;
        }
        // Refresh with the new settings
        redraw();
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND_IMAGE, wasBackgroundImage, self -> self.getValue().getBackgroundImage());
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_COLORS, wasGradientColors, self -> self.getValue().getGradientColors());
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_PERCENTS, wasGradientPercents, self -> self.getValue().getGradientPercents());
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_VERTICAL, wasGradientVertical, self -> self.getValue().getGradientVertical());
    }

    /**
     * Set the image to be drawn in the background of the label.
     *
     * @param image the image to be drawn in the background
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public void setBackground(Image image) {
        checkWidget();
        Image wasBackgroundImage = getValue().getBackgroundImage();
        int[] wasGradientPercents = getValue().getGradientPercents();
        wasGradientPercents = dev.equo.swt.ChangeMarks.copy(wasGradientPercents);
        Color[] wasGradientColors = getValue().getGradientColors();
        wasGradientColors = dev.equo.swt.ChangeMarks.copy(wasGradientColors);
        image = GraphicsUtils.copyImage(getDisplay(), image);
        if (!java.util.Objects.equals(this.backgroundImage, image)) {
            ControlHelper.backgroundImageChanged(this);
        }
        if (image == backgroundImage) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_COLORS, wasGradientColors, self -> self.getValue().getGradientColors());
            dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_PERCENTS, wasGradientPercents, self -> self.getValue().getGradientPercents());
            dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND_IMAGE, wasBackgroundImage, self -> self.getValue().getBackgroundImage());
            return;
        }
        if (image != null) {
            gradientColors = null;
            gradientPercents = null;
        }
        backgroundImage = image;
        redraw();
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_COLORS, wasGradientColors, self -> self.getValue().getGradientColors());
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.GRADIENT_PERCENTS, wasGradientPercents, self -> self.getValue().getGradientPercents());
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BACKGROUND_IMAGE, wasBackgroundImage, self -> self.getValue().getBackgroundImage());
    }

    /**
     * Set the label's bottom margin, in points.
     *
     * @param bottomMargin the bottom margin of the label, which must be equal to or greater than zero
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.6
     */
    public void setBottomMargin(int bottomMargin) {
        checkWidget();
        int wasBottomMargin = getValue().getBottomMargin();
        if (this.bottomMargin == bottomMargin || bottomMargin < 0) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BOTTOM_MARGIN, wasBottomMargin, self -> self.getValue().getBottomMargin());
            return;
        }
        this.bottomMargin = bottomMargin;
        redraw();
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.BOTTOM_MARGIN, wasBottomMargin, self -> self.getValue().getBottomMargin());
    }

    @Override
    public void setFont(Font font) {
        Font wasFont = dev.equo.swt.ChangeMarks.read(this, self -> self.getValue().getFont());
        super.setFont(font);
        redraw();
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.FONT, wasFont, self -> self.getValue().getFont());
    }

    /**
     * Set the label's Image.
     * The value <code>null</code> clears it.
     *
     * @param image the image to be displayed in the label or null
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public void setImage(Image image) {
        checkWidget();
        image = GraphicsUtils.copyImage(getDisplay(), image);
        if (!java.util.Objects.equals(this.image, image)) {
            getValue().markDirty(VCLabel.IMAGE);
        }
        if (image != this.image) {
            this.image = image;
            redraw();
        }
    }

    /**
     * Set the label's horizontal left margin, in points.
     *
     * @param leftMargin the left margin of the label, which must be equal to or greater than zero
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.6
     */
    public void setLeftMargin(int leftMargin) {
        checkWidget();
        int wasLeftMargin = getValue().getLeftMargin();
        if (this.leftMargin == leftMargin || leftMargin < 0) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.LEFT_MARGIN, wasLeftMargin, self -> self.getValue().getLeftMargin());
            return;
        }
        this.leftMargin = leftMargin;
        redraw();
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.LEFT_MARGIN, wasLeftMargin, self -> self.getValue().getLeftMargin());
    }

    /**
     * Set the label's margins, in points.
     *
     * @param leftMargin the left margin.
     * @param topMargin the top margin.
     * @param rightMargin the right margin.
     * @param bottomMargin the bottom margin.
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.6
     */
    public void setMargins(int leftMargin, int topMargin, int rightMargin, int bottomMargin) {
        checkWidget();
        if (this.topMargin != topMargin) {
            getValue().markDirty(VCLabel.TOP_MARGIN);
        }
        if (this.rightMargin != rightMargin) {
            getValue().markDirty(VCLabel.RIGHT_MARGIN);
        }
        if (this.leftMargin != leftMargin) {
            getValue().markDirty(VCLabel.LEFT_MARGIN);
        }
        if (this.bottomMargin != bottomMargin) {
            getValue().markDirty(VCLabel.BOTTOM_MARGIN);
        }
        this.leftMargin = Math.max(0, leftMargin);
        this.topMargin = Math.max(0, topMargin);
        this.rightMargin = Math.max(0, rightMargin);
        this.bottomMargin = Math.max(0, bottomMargin);
        redraw();
    }

    /**
     * Set the label's right margin, in points.
     *
     * @param rightMargin the right margin of the label, which must be equal to or greater than zero
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.6
     */
    public void setRightMargin(int rightMargin) {
        checkWidget();
        int wasRightMargin = getValue().getRightMargin();
        if (this.rightMargin == rightMargin || rightMargin < 0) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.RIGHT_MARGIN, wasRightMargin, self -> self.getValue().getRightMargin());
            return;
        }
        this.rightMargin = rightMargin;
        redraw();
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.RIGHT_MARGIN, wasRightMargin, self -> self.getValue().getRightMargin());
    }

    /**
     * Set the label's text.
     * The value <code>null</code> clears it.
     * <p>
     * Mnemonics are indicated by an '&amp;' that causes the next
     * character to be the mnemonic.  When the user presses a
     * key sequence that matches the mnemonic, focus is assigned
     * to the control that follows the label. On most platforms,
     * the mnemonic appears underlined but may be emphasised in a
     * platform specific manner.  The mnemonic indicator character
     * '&amp;' can be escaped by doubling it in the string, causing
     * a single '&amp;' to be displayed.
     * </p><p>
     * Note: If control characters like '\n', '\t' etc. are used
     * in the string, then the behavior is platform dependent.
     * </p>
     *
     * @param text the text to be displayed in the label or null
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public void setText(String text) {
        checkWidget();
        if (!java.util.Objects.equals(this.text, text)) {
            getValue().markDirty(VCLabel.TEXT);
            org.eclipse.swt.widgets.ControlHelper.relayoutAfterTextChange(getApi());
        }
        //$NON-NLS-1$
        if (text == null)
            text = "";
        if (!text.equals(this.text)) {
            this.text = text;
            redraw();
        }
    }

    @Override
    public void setToolTipText(String string) {
        String wasToolTipText = dev.equo.swt.ChangeMarks.read(this, self -> self.getValue().getToolTipText());
        super.setToolTipText(string);
        appToolTipText = super.getToolTipText();
        CLabelHelper.updateShownToolTip(this);
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.TOOL_TIP_TEXT, wasToolTipText, self -> self.getValue().getToolTipText());
    }

    /**
     * Set the label's top margin, in points.
     *
     * @param topMargin the top margin of the label, which must be equal to or greater than zero
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.6
     */
    public void setTopMargin(int topMargin) {
        checkWidget();
        int wasTopMargin = getValue().getTopMargin();
        if (this.topMargin == topMargin || topMargin < 0) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.TOP_MARGIN, wasTopMargin, self -> self.getValue().getTopMargin());
            return;
        }
        this.topMargin = topMargin;
        redraw();
        dev.equo.swt.ChangeMarks.ifChanged(this, VCLabel.TOP_MARGIN, wasTopMargin, self -> self.getValue().getTopMargin());
    }

    /**
     * Shorten the given text <code>t</code> so that its length doesn't exceed
     * the given width. The default implementation replaces characters in the
     * center of the original string with an ellipsis ("...").
     * Override if you need a different strategy.
     *
     * @param gc the gc to use for text measurement
     * @param t the text to shorten
     * @param width the width to shorten the text to, in points
     * @return the shortened text
     */
    public String shortenText(GC gc, String t, int width) {
        if (t == null)
            return null;
        int w = gc.textExtent(ELLIPSIS, DRAW_FLAGS).x;
        if (width <= w)
            return t;
        int l = t.length();
        int max = l / 2;
        int min = 0;
        int mid = (max + min) / 2 - 1;
        if (mid <= 0)
            return t;
        TextLayout layout = new TextLayout(getDisplay());
        layout.setText(t);
        mid = validateOffset(layout, mid);
        while (min < mid && mid < max) {
            String s1 = t.substring(0, mid);
            String s2 = t.substring(validateOffset(layout, l - mid), l);
            int l1 = gc.textExtent(s1, DRAW_FLAGS).x;
            int l2 = gc.textExtent(s2, DRAW_FLAGS).x;
            if (l1 + w + l2 > width) {
                max = mid;
                mid = validateOffset(layout, (max + min) / 2);
            } else if (l1 + w + l2 < width) {
                min = mid;
                mid = validateOffset(layout, (max + min) / 2);
            } else {
                min = max;
            }
        }
        String result = mid == 0 ? t : t.substring(0, mid) + ELLIPSIS + t.substring(validateOffset(layout, l - mid), l);
        layout.dispose();
        return result;
    }

    int validateOffset(TextLayout layout, int offset) {
        int nextOffset = layout.getNextOffset(offset, SWT.MOVEMENT_CLUSTER);
        if (nextOffset != offset)
            return layout.getPreviousOffset(nextOffset, SWT.MOVEMENT_CLUSTER);
        return offset;
    }

    @Override
    public void redraw() {
        super.redraw();
        CLabelHelper.updateShownToolTip(this);
    }

    void _setShownToolTip(String string) {
        super.setToolTipText(string);
    }

    static int _drawFlags() {
        return DRAW_FLAGS;
    }

    protected void _hookEvents() {
        super._hookEvents();
    }

    public CLabel getApi() {
        if (api == null)
            api = CLabel.createApi(this);
        return (CLabel) api;
    }

    public VCLabel getValue() {
        if (value == null)
            value = new VCLabel(this);
        return (VCLabel) value;
    }
}
