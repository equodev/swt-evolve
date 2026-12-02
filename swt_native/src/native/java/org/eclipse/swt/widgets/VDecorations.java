package org.eclipse.swt.widgets;

import org.eclipse.swt.*;
import org.eclipse.swt.graphics.*;

public class VDecorations extends VCanvas {

    protected VDecorations() {
    }

    protected VDecorations(DartDecorations impl) {
        super(impl);
    }

    public Button getDefaultButton() {
        Button val = ((DartDecorations) impl).defaultButton;
        if (val != null && !(val.getImpl() instanceof DartButton))
            return null;
        return val;
    }

    public void setDefaultButton(Button value) {
        ((DartDecorations) impl).defaultButton = value;
    }

    public Image getImage() {
        Image val = ((DartDecorations) impl).image;
        if (val != null && !(val.getImpl() instanceof DartImage))
            return null;
        return val;
    }

    public void setImage(Image value) {
        ((DartDecorations) impl).image = value;
    }

    public Image[] getImages() {
        Image[] values = ((DartDecorations) impl).images;
        if (values == null)
            return null;
        int kept = 0;
        for (Image v : values) if (v != null)
            kept++;
        if (kept == values.length)
            return values;
        Image[] result = new Image[kept];
        kept = 0;
        for (Image v : values) if (v != null)
            result[kept++] = v;
        return result;
    }

    public void setImages(Image[] value) {
        ((DartDecorations) impl).images = value;
    }

    public boolean getMaximized() {
        return ((DartDecorations) impl).getMaximized();
    }

    public void setMaximized(boolean value) {
        ((DartDecorations) impl).maximized = value;
    }

    public Menu getMenuBar() {
        Menu val = ((DartDecorations) impl).menuBar;
        if (val != null && !(val.getImpl() instanceof DartMenu))
            return null;
        return val;
    }

    public void setMenuBar(Menu value) {
        ((DartDecorations) impl).menuBar = value;
    }

    public boolean getMinimized() {
        return ((DartDecorations) impl).getMinimized();
    }

    public void setMinimized(boolean value) {
        ((DartDecorations) impl).minimized = value;
    }

    public String getText() {
        return ((DartDecorations) impl).getText();
    }

    public void setText(String value) {
        ((DartDecorations) impl).text = value;
    }

    public int getMenuStripHeight() {
        return ((DartDecorations) impl).wireMenuStripHeight();
    }

    public boolean getOwnMenuStrip() {
        return ((DartDecorations) impl).wireOwnMenuStrip();
    }

    public boolean getMenuInStatusBar() {
        return ((DartDecorations) impl).wireMenuInStatusBar();
    }

    public static final int MENU_BAR = 1536;

    public static final int MENU_IN_STATUS_BAR = 1540;

    public static final int MENU_STRIP_HEIGHT = 1537;

    public static final int OWN_MENU_STRIP = 1538;

    public static final int TEXT = 1539;

    @Override
    public String wireName(int key) {
        switch(key) {
            case MENU_BAR:
                return "menuBar";
            case TEXT:
                return "text";
            case MENU_STRIP_HEIGHT:
                return "menuStripHeight";
            case OWN_MENU_STRIP:
                return "ownMenuStrip";
            case MENU_IN_STATUS_BAR:
                return "menuInStatusBar";
        }
        return super.wireName(key);
    }

    @Override
    public boolean writeWire(dev.equo.swt.WidgetWire w, int key) {
        switch(key) {
            case 1161:
                return false;
            case 1536:
                w.ref(getMenuBar());
                return true;
            case 1539:
                w.write(getText());
                return true;
            case 1537:
                w.write((int) getMenuStripHeight());
                return true;
            case 1538:
                w.write(getOwnMenuStrip());
                return true;
            case 1540:
                w.write(getMenuInStatusBar());
                return true;
        }
        return super.writeWire(w, key);
    }

    @Override
    public int writeWireWhole(dev.equo.swt.WidgetWire w, int key) {
        switch(key) {
            case 1161:
                return dev.equo.swt.WidgetWire.UNHANDLED;
            case 1536:
                {
                    Menu v_ = getMenuBar();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(1536);
                    w.ref(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 1539:
                {
                    String v_ = getText();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    if (v_.isEmpty())
                        return dev.equo.swt.WidgetWire.AT_EMPTY;
                    w.key(1539);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 1537:
                {
                    int v_ = getMenuStripHeight();
                    if (v_ == 0)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(1537);
                    w.write((int) v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 1538:
                {
                    boolean v_ = getOwnMenuStrip();
                    if (!v_)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(1538);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 1540:
                {
                    boolean v_ = getMenuInStatusBar();
                    if (!v_)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(1540);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
        }
        return super.writeWireWhole(w, key);
    }

    private static final int[] wireKeys_ = dev.equo.swt.WidgetWire.concat(VCanvas.allWireKeys_(), new int[] { 1536, 1539, 1537, 1538, 1540 });

    protected static int[] allWireKeys_() {
        return wireKeys_;
    }

    @Override
    public int[] wireKeys() {
        return wireKeys_;
    }

    @Override
    public boolean wireAlways(int key) {
        return super.wireAlways(key);
    }

    @Override
    public boolean wireKeepsEmpty(int key) {
        return super.wireKeepsEmpty(key);
    }
}
