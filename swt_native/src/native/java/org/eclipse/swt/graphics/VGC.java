package org.eclipse.swt.graphics;

import java.util.*;
import org.eclipse.swt.*;

public class VGC extends VResource {

    protected VGC() {
    }

    protected VGC(DartGC impl) {
        super(impl);
    }

    public boolean getXORMode() {
        return ((DartGC) impl).getXORMode();
    }

    public void setXORMode(boolean value) {
        ((DartGC) impl).XORMode = value;
    }

    public boolean getAdvanced() {
        return ((DartGC) impl).getAdvanced();
    }

    public void setAdvanced(boolean value) {
        ((DartGC) impl).advanced = value;
    }

    public Integer getAlpha() {
        int value = ((DartGC) impl).getAlpha();
        return value == 255 ? null : value;
    }

    public void setAlpha(Integer value) {
        ((DartGC) impl).alpha = value == null ? 255 : value;
    }

    public int getAntialias() {
        return ((DartGC) impl).getAntialias();
    }

    public void setAntialias(int value) {
        ((DartGC) impl).antialias = value;
    }

    public Color getBackground() {
        return ((DartGC) impl).background;
    }

    public void setBackground(Color value) {
        ((DartGC) impl).background = value;
    }

    public Pattern getBackgroundPattern() {
        Pattern val = ((DartGC) impl).backgroundPattern;
        if (val != null && !(val.getImpl() instanceof DartPattern))
            return null;
        return val;
    }

    public void setBackgroundPattern(Pattern value) {
        ((DartGC) impl).backgroundPattern = value;
    }

    public Rectangle getClipping() {
        return ((DartGC) impl).clipping;
    }

    public void setClipping(Rectangle value) {
        ((DartGC) impl).clipping = value;
    }

    public PathData getClippingPath() {
        return ((DartGC) impl).clippingPath;
    }

    public void setClippingPath(PathData value) {
        ((DartGC) impl).clippingPath = value;
    }

    public int[] getClippingRects() {
        return ((DartGC) impl).clippingRects;
    }

    public void setClippingRects(int[] value) {
        ((DartGC) impl).clippingRects = value;
    }

    public Integer getFillRule() {
        int value = ((DartGC) impl).getFillRule();
        return value == 1 ? null : value;
    }

    public void setFillRule(Integer value) {
        ((DartGC) impl).fillRule = value == null ? 1 : value;
    }

    public Font getFont() {
        Font val = ((DartGC) impl).font;
        if (val != null && !(val.getImpl() instanceof DartFont))
            return null;
        return val;
    }

    public void setFont(Font value) {
        ((DartGC) impl).font = value;
    }

    public Color getForeground() {
        return ((DartGC) impl).foreground;
    }

    public void setForeground(Color value) {
        ((DartGC) impl).foreground = value;
    }

    public Pattern getForegroundPattern() {
        Pattern val = ((DartGC) impl).foregroundPattern;
        if (val != null && !(val.getImpl() instanceof DartPattern))
            return null;
        return val;
    }

    public void setForegroundPattern(Pattern value) {
        ((DartGC) impl).foregroundPattern = value;
    }

    public int getInterpolation() {
        return ((DartGC) impl).getInterpolation();
    }

    public void setInterpolation(int value) {
        ((DartGC) impl).interpolation = value;
    }

    public LineAttributes getLineAttributes() {
        return ((DartGC) impl).lineAttributes;
    }

    public void setLineAttributes(LineAttributes value) {
        ((DartGC) impl).lineAttributes = value;
    }

    public Integer getLineCap() {
        int value = ((DartGC) impl).getLineCap();
        return value == 1 ? null : value;
    }

    public void setLineCap(Integer value) {
        ((DartGC) impl).lineCap = value == null ? 1 : value;
    }

    public int[] getLineDash() {
        return ((DartGC) impl).lineDash;
    }

    public void setLineDash(int[] value) {
        ((DartGC) impl).lineDash = value;
    }

    public Integer getLineJoin() {
        int value = ((DartGC) impl).getLineJoin();
        return value == 1 ? null : value;
    }

    public void setLineJoin(Integer value) {
        ((DartGC) impl).lineJoin = value == null ? 1 : value;
    }

    public Integer getLineStyle() {
        int value = ((DartGC) impl).getLineStyle();
        return value == 1 ? null : value;
    }

    public void setLineStyle(Integer value) {
        ((DartGC) impl).lineStyle = value == null ? 1 : value;
    }

    public int getLineWidth() {
        return ((DartGC) impl).getLineWidth();
    }

    public void setLineWidth(int value) {
        ((DartGC) impl).lineWidth = value;
    }

    public int getStyle() {
        return ((DartGC) impl).getStyle();
    }

    public void setStyle(int value) {
        ((DartGC) impl).style = value;
    }

    public int getTextAntialias() {
        return ((DartGC) impl).getTextAntialias();
    }

    public void setTextAntialias(int value) {
        ((DartGC) impl).textAntialias = value;
    }

    public Transform getTransform() {
        Transform val = ((DartGC) impl).transform;
        if (val != null && !(val.getImpl() instanceof DartTransform))
            return null;
        return val;
    }

    public void setTransform(Transform value) {
        ((DartGC) impl).transform = value;
    }

    public static class VGCCopyAreaImageintint implements dev.equo.swt.GcWire.Op {

        public Image image;

        public int x;

        public int y;

        private static final ThreadLocal<VGCCopyAreaImageintint> REUSED = ThreadLocal.withInitial(VGCCopyAreaImageintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCCopyAreaImageintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "wii";
        }

        @Override
        public int number() {
            return 136;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            {
                dev.equo.swt.WidgetWire ww = w.scratch();
                ww.image(image);
                w.w(ww);
            }
            w.i(x);
            w.i(y);
        }

        @Override
        public String[] wireKinds() {
            return new String[] { "image" };
        }
    }

    public static class VGCCopyAreaintintintintintintboolean implements dev.equo.swt.GcWire.Op {

        public int srcX;

        public int srcY;

        public int width;

        public int height;

        public int destX;

        public int destY;

        public boolean paint;

        private static final ThreadLocal<VGCCopyAreaintintintintintintboolean> REUSED = ThreadLocal.withInitial(VGCCopyAreaintintintintintintboolean::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCCopyAreaintintintintintintboolean reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiiiiib";
        }

        @Override
        public int number() {
            return 138;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(srcX);
            w.i(srcY);
            w.i(width);
            w.i(height);
            w.i(destX);
            w.i(destY);
            w.b(paint);
        }
    }

    public static class VGCDrawArcintintintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        public int startAngle;

        public int arcAngle;

        private static final ThreadLocal<VGCDrawArcintintintintintint> REUSED = ThreadLocal.withInitial(VGCDrawArcintintintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawArcintintintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiiiii";
        }

        @Override
        public int number() {
            return 139;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
            w.i(startAngle);
            w.i(arcAngle);
        }
    }

    public static class VGCDrawFocusintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        private static final ThreadLocal<VGCDrawFocusintintintint> REUSED = ThreadLocal.withInitial(VGCDrawFocusintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawFocusintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiii";
        }

        @Override
        public int number() {
            return 140;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
        }
    }

    public static class VGCDrawImageImageintint implements dev.equo.swt.GcWire.Op {

        public Image image;

        public int x;

        public int y;

        private static final ThreadLocal<VGCDrawImageImageintint> REUSED = ThreadLocal.withInitial(VGCDrawImageImageintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawImageImageintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "wii";
        }

        @Override
        public int number() {
            return 141;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            {
                dev.equo.swt.WidgetWire ww = w.scratch();
                ww.image(image);
                w.w(ww);
            }
            w.i(x);
            w.i(y);
        }

        @Override
        public String[] wireKinds() {
            return new String[] { "image" };
        }
    }

    public static class VGCDrawImageImageintintintint implements dev.equo.swt.GcWire.Op {

        public Image image;

        public int destX;

        public int destY;

        public int destWidth;

        public int destHeight;

        private static final ThreadLocal<VGCDrawImageImageintintintint> REUSED = ThreadLocal.withInitial(VGCDrawImageImageintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawImageImageintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "wiiii";
        }

        @Override
        public int number() {
            return 142;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            {
                dev.equo.swt.WidgetWire ww = w.scratch();
                ww.image(image);
                w.w(ww);
            }
            w.i(destX);
            w.i(destY);
            w.i(destWidth);
            w.i(destHeight);
        }

        @Override
        public String[] wireKinds() {
            return new String[] { "image" };
        }
    }

    public static class VGCDrawImageImageintintintintintintintint implements dev.equo.swt.GcWire.Op {

        public Image image;

        public int srcX;

        public int srcY;

        public int srcWidth;

        public int srcHeight;

        public int destX;

        public int destY;

        public int destWidth;

        public int destHeight;

        private static final ThreadLocal<VGCDrawImageImageintintintintintintintint> REUSED = ThreadLocal.withInitial(VGCDrawImageImageintintintintintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawImageImageintintintintintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "wiiiiiiii";
        }

        @Override
        public int number() {
            return 143;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            {
                dev.equo.swt.WidgetWire ww = w.scratch();
                ww.image(image);
                w.w(ww);
            }
            w.i(srcX);
            w.i(srcY);
            w.i(srcWidth);
            w.i(srcHeight);
            w.i(destX);
            w.i(destY);
            w.i(destWidth);
            w.i(destHeight);
        }

        @Override
        public String[] wireKinds() {
            return new String[] { "image" };
        }
    }

    public static class VGCDrawLineintintintint implements dev.equo.swt.GcWire.Op {

        public int x1;

        public int y1;

        public int x2;

        public int y2;

        private static final ThreadLocal<VGCDrawLineintintintint> REUSED = ThreadLocal.withInitial(VGCDrawLineintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawLineintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiii";
        }

        @Override
        public int number() {
            return 144;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x1);
            w.i(y1);
            w.i(x2);
            w.i(y2);
        }
    }

    public static class VGCDrawOvalintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        private static final ThreadLocal<VGCDrawOvalintintintint> REUSED = ThreadLocal.withInitial(VGCDrawOvalintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawOvalintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiii";
        }

        @Override
        public int number() {
            return 145;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
        }
    }

    public static class VGCDrawPathPath implements dev.equo.swt.GcWire.Op {

        public Path path;

        private static final ThreadLocal<VGCDrawPathPath> REUSED = ThreadLocal.withInitial(VGCDrawPathPath::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawPathPath reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "w";
        }

        @Override
        public int number() {
            return 146;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            {
                dev.equo.swt.WidgetWire ww = w.scratch();
                ww.object((path == null || path.isDisposed() ? null : ((DartPath) path.getImpl()).getValue()));
                w.w(ww);
            }
        }

        @Override
        public String[] wireKinds() {
            return new String[] { "object:VPath" };
        }
    }

    public static class VGCDrawPointintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        private static final ThreadLocal<VGCDrawPointintint> REUSED = ThreadLocal.withInitial(VGCDrawPointintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawPointintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "ii";
        }

        @Override
        public int number() {
            return 147;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
        }
    }

    public static class VGCDrawPolygonint implements dev.equo.swt.GcWire.Op {

        public int[] pointArray;

        private static final ThreadLocal<VGCDrawPolygonint> REUSED = ThreadLocal.withInitial(VGCDrawPolygonint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawPolygonint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "I";
        }

        @Override
        public int number() {
            return 148;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.ints(pointArray);
        }
    }

    public static class VGCDrawPolylineint implements dev.equo.swt.GcWire.Op {

        public int[] pointArray;

        private static final ThreadLocal<VGCDrawPolylineint> REUSED = ThreadLocal.withInitial(VGCDrawPolylineint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawPolylineint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "I";
        }

        @Override
        public int number() {
            return 149;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.ints(pointArray);
        }
    }

    public static class VGCDrawRectangleintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        private static final ThreadLocal<VGCDrawRectangleintintintint> REUSED = ThreadLocal.withInitial(VGCDrawRectangleintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawRectangleintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiii";
        }

        @Override
        public int number() {
            return 150;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
        }
    }

    public static class VGCDrawRoundRectangleintintintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        public int arcWidth;

        public int arcHeight;

        private static final ThreadLocal<VGCDrawRoundRectangleintintintintintint> REUSED = ThreadLocal.withInitial(VGCDrawRoundRectangleintintintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawRoundRectangleintintintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiiiii";
        }

        @Override
        public int number() {
            return 151;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
            w.i(arcWidth);
            w.i(arcHeight);
        }
    }

    public static class VGCDrawTextStringintintint implements dev.equo.swt.GcWire.Op {

        public String string;

        public int x;

        public int y;

        public int flags;

        private static final ThreadLocal<VGCDrawTextStringintintint> REUSED = ThreadLocal.withInitial(VGCDrawTextStringintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCDrawTextStringintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "siii";
        }

        @Override
        public int number() {
            return 152;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.s(string);
            w.i(x);
            w.i(y);
            w.i(flags);
        }
    }

    public static class VGCFillArcintintintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        public int startAngle;

        public int arcAngle;

        private static final ThreadLocal<VGCFillArcintintintintintint> REUSED = ThreadLocal.withInitial(VGCFillArcintintintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCFillArcintintintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiiiii";
        }

        @Override
        public int number() {
            return 171;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
            w.i(startAngle);
            w.i(arcAngle);
        }
    }

    public static class VGCFillGradientRectangleintintintintboolean implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        public boolean vertical;

        private static final ThreadLocal<VGCFillGradientRectangleintintintintboolean> REUSED = ThreadLocal.withInitial(VGCFillGradientRectangleintintintintboolean::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCFillGradientRectangleintintintintboolean reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiiib";
        }

        @Override
        public int number() {
            return 172;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
            w.b(vertical);
        }
    }

    public static class VGCFillOvalintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        private static final ThreadLocal<VGCFillOvalintintintint> REUSED = ThreadLocal.withInitial(VGCFillOvalintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCFillOvalintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiii";
        }

        @Override
        public int number() {
            return 173;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
        }
    }

    public static class VGCFillPathPath implements dev.equo.swt.GcWire.Op {

        public Path path;

        private static final ThreadLocal<VGCFillPathPath> REUSED = ThreadLocal.withInitial(VGCFillPathPath::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCFillPathPath reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "w";
        }

        @Override
        public int number() {
            return 174;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            {
                dev.equo.swt.WidgetWire ww = w.scratch();
                ww.object((path == null || path.isDisposed() ? null : ((DartPath) path.getImpl()).getValue()));
                w.w(ww);
            }
        }

        @Override
        public String[] wireKinds() {
            return new String[] { "object:VPath" };
        }
    }

    public static class VGCFillPolygonint implements dev.equo.swt.GcWire.Op {

        public int[] pointArray;

        private static final ThreadLocal<VGCFillPolygonint> REUSED = ThreadLocal.withInitial(VGCFillPolygonint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCFillPolygonint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "I";
        }

        @Override
        public int number() {
            return 175;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.ints(pointArray);
        }
    }

    public static class VGCFillRectangleintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        private static final ThreadLocal<VGCFillRectangleintintintint> REUSED = ThreadLocal.withInitial(VGCFillRectangleintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCFillRectangleintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiii";
        }

        @Override
        public int number() {
            return 176;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
        }
    }

    public static class VGCFillRoundRectangleintintintintintint implements dev.equo.swt.GcWire.Op {

        public int x;

        public int y;

        public int width;

        public int height;

        public int arcWidth;

        public int arcHeight;

        private static final ThreadLocal<VGCFillRoundRectangleintintintintintint> REUSED = ThreadLocal.withInitial(VGCFillRoundRectangleintintintintintint::new);

        public static /**
         * This thread's op to fill and send.
         */
        VGCFillRoundRectangleintintintintintint reused() {
            return REUSED.get();
        }

        @Override
        public String signature() {
            return "iiiiii";
        }

        @Override
        public int number() {
            return 177;
        }

        @Override
        public void writeBinary(dev.equo.swt.GcWire w) {
            w.i(x);
            w.i(y);
            w.i(width);
            w.i(height);
            w.i(arcWidth);
            w.i(arcHeight);
        }
    }

    public Path getClippingText() {
        return ((DartGC) impl).wireClippingText();
    }

    public float getLineDashOffset() {
        return ((DartGC) impl).wireLineDashOffset();
    }

    public float getBufferScale() {
        return ((DartGC) impl).wireBufferScale();
    }

    public float getBufferScaleY() {
        return ((DartGC) impl).wireBufferScaleY();
    }

    public Boolean getThemedCanvas() {
        return ((DartGC) impl).wireThemedCanvas();
    }

    public Boolean getKeepDataColors() {
        return ((DartGC) impl).wireKeepDataColors();
    }

    public RGB[] getHoverFills() {
        return ((DartGC) impl).wireHoverFills();
    }

    public RGB[] getSelectionFills() {
        return ((DartGC) impl).wireSelectionFills();
    }

    public static final int XORMODE = 2432;

    public static final int ALPHA = 2433;

    public static final int ANTIALIAS = 2434;

    public static final int BACKGROUND = 2435;

    public static final int BACKGROUND_PATTERN = 2436;

    public static final int BUFFER_SCALE = 2437;

    public static final int BUFFER_SCALE_Y = 2458;

    public static final int CLIPPING = 2438;

    public static final int CLIPPING_PATH = 2439;

    public static final int CLIPPING_RECTS = 2440;

    public static final int CLIPPING_TEXT = 2441;

    public static final int FILL_RULE = 2442;

    public static final int FONT = 2443;

    public static final int FOREGROUND = 2444;

    public static final int FOREGROUND_PATTERN = 2445;

    public static final int HOVER_FILLS = 2446;

    public static final int INTERPOLATION = 2447;

    public static final int KEEP_DATA_COLORS = 2459;

    public static final int LINE_CAP = 2448;

    public static final int LINE_DASH = 2449;

    public static final int LINE_DASH_OFFSET = 2450;

    public static final int LINE_JOIN = 2451;

    public static final int LINE_STYLE = 2452;

    public static final int LINE_WIDTH = 2453;

    public static final int SELECTION_FILLS = 2454;

    public static final int STYLE = 2455;

    public static final int THEMED_CANVAS = 2456;

    public static final int TRANSFORM = 2457;

    @Override
    public String wireName(int key) {
        switch(key) {
            case XORMODE:
                return "XORMode";
            case ALPHA:
                return "alpha";
            case ANTIALIAS:
                return "antialias";
            case BACKGROUND:
                return "background";
            case BACKGROUND_PATTERN:
                return "backgroundPattern";
            case CLIPPING:
                return "clipping";
            case CLIPPING_PATH:
                return "clippingPath";
            case CLIPPING_RECTS:
                return "clippingRects";
            case FILL_RULE:
                return "fillRule";
            case FONT:
                return "font";
            case FOREGROUND:
                return "foreground";
            case FOREGROUND_PATTERN:
                return "foregroundPattern";
            case INTERPOLATION:
                return "interpolation";
            case LINE_CAP:
                return "lineCap";
            case LINE_DASH:
                return "lineDash";
            case LINE_JOIN:
                return "lineJoin";
            case LINE_STYLE:
                return "lineStyle";
            case LINE_WIDTH:
                return "lineWidth";
            case STYLE:
                return "style";
            case TRANSFORM:
                return "transform";
            case CLIPPING_TEXT:
                return "clippingText";
            case LINE_DASH_OFFSET:
                return "lineDashOffset";
            case BUFFER_SCALE:
                return "bufferScale";
            case BUFFER_SCALE_Y:
                return "bufferScaleY";
            case THEMED_CANVAS:
                return "themedCanvas";
            case KEEP_DATA_COLORS:
                return "keepDataColors";
            case HOVER_FILLS:
                return "hoverFills";
            case SELECTION_FILLS:
                return "selectionFills";
        }
        return super.wireName(key);
    }

    @Override
    public boolean writeWire(dev.equo.swt.WidgetWire w, int key) {
        switch(key) {
            case 2432:
                w.write(getXORMode());
                return true;
            case 2433:
                w.write(getAlpha());
                return true;
            case 2434:
                w.write((int) getAntialias());
                return true;
            case 2435:
                w.write(getBackground());
                return true;
            case 2436:
                w.object((getBackgroundPattern() == null || getBackgroundPattern().isDisposed() ? null : ((DartPattern) getBackgroundPattern().getImpl()).getValue()));
                return true;
            case 2438:
                w.write(getClipping());
                return true;
            case 2439:
                w.object(getClippingPath());
                return true;
            case 2440:
                w.write(getClippingRects());
                return true;
            case 2442:
                w.write(getFillRule());
                return true;
            case 2443:
                w.object((getFont() == null || getFont().isDisposed() ? null : ((DartFont) getFont().getImpl()).getValue()));
                return true;
            case 2444:
                w.write(getForeground());
                return true;
            case 2445:
                w.object((getForegroundPattern() == null || getForegroundPattern().isDisposed() ? null : ((DartPattern) getForegroundPattern().getImpl()).getValue()));
                return true;
            case 2447:
                w.write((int) getInterpolation());
                return true;
            case 2448:
                w.write(getLineCap());
                return true;
            case 2449:
                w.write(getLineDash());
                return true;
            case 2451:
                w.write(getLineJoin());
                return true;
            case 2452:
                w.write(getLineStyle());
                return true;
            case 2453:
                w.write((int) getLineWidth());
                return true;
            case 2455:
                w.write((int) getStyle());
                return true;
            case 2457:
                w.object((getTransform() == null || getTransform().isDisposed() ? null : ((DartTransform) getTransform().getImpl()).getValue()));
                return true;
            case 2441:
                w.object((getClippingText() == null || getClippingText().isDisposed() ? null : ((DartPath) getClippingText().getImpl()).getValue()));
                return true;
            case 2450:
                w.write(getLineDashOffset());
                return true;
            case 2437:
                w.write(getBufferScale());
                return true;
            case 2458:
                w.write(getBufferScaleY());
                return true;
            case 2456:
                w.write(getThemedCanvas());
                return true;
            case 2459:
                w.write(getKeepDataColors());
                return true;
            case 2446:
                {
                    RGB[] a_ = getHoverFills();
                    if (a_ == null)
                        w.listSize(-1);
                    else {
                        w.listSize(a_.length);
                        for (RGB e_ : a_) w.write(e_);
                    }
                }
                return true;
            case 2454:
                {
                    RGB[] a_ = getSelectionFills();
                    if (a_ == null)
                        w.listSize(-1);
                    else {
                        w.listSize(a_.length);
                        for (RGB e_ : a_) w.write(e_);
                    }
                }
                return true;
        }
        return super.writeWire(w, key);
    }

    @Override
    public int writeWireWhole(dev.equo.swt.WidgetWire w, int key) {
        switch(key) {
            case 2432:
                {
                    boolean v_ = getXORMode();
                    if (!v_)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2432);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2433:
                {
                    Integer v_ = getAlpha();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2433);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2434:
                {
                    int v_ = getAntialias();
                    if (v_ == 0)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2434);
                    w.write((int) v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2435:
                {
                    Color v_ = getBackground();
                    if (v_ == null || v_.isDisposed())
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2435);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2436:
                {
                    Pattern v_ = getBackgroundPattern();
                    dev.equo.swt.WireObject o_ = (v_ == null || v_.isDisposed() ? null : ((DartPattern) v_.getImpl()).getValue());
                    if (o_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2436);
                    w.object(o_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2438:
                {
                    Rectangle v_ = getClipping();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2438);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2439:
                {
                    PathData v_ = getClippingPath();
                    dev.equo.swt.WireObject o_ = v_;
                    if (o_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2439);
                    w.object(o_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2440:
                {
                    int[] v_ = getClippingRects();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    if (v_.length == 0)
                        return dev.equo.swt.WidgetWire.AT_EMPTY;
                    w.key(2440);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2442:
                {
                    Integer v_ = getFillRule();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2442);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2443:
                {
                    Font v_ = getFont();
                    dev.equo.swt.WireObject o_ = (v_ == null || v_.isDisposed() ? null : ((DartFont) v_.getImpl()).getValue());
                    if (o_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2443);
                    w.object(o_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2444:
                {
                    Color v_ = getForeground();
                    if (v_ == null || v_.isDisposed())
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2444);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2445:
                {
                    Pattern v_ = getForegroundPattern();
                    dev.equo.swt.WireObject o_ = (v_ == null || v_.isDisposed() ? null : ((DartPattern) v_.getImpl()).getValue());
                    if (o_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2445);
                    w.object(o_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2447:
                {
                    int v_ = getInterpolation();
                    if (v_ == 0)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2447);
                    w.write((int) v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2448:
                {
                    Integer v_ = getLineCap();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2448);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2449:
                {
                    int[] v_ = getLineDash();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    if (v_.length == 0)
                        return dev.equo.swt.WidgetWire.AT_EMPTY;
                    w.key(2449);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2451:
                {
                    Integer v_ = getLineJoin();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2451);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2452:
                {
                    Integer v_ = getLineStyle();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2452);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2453:
                {
                    int v_ = getLineWidth();
                    if (v_ == 0)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2453);
                    w.write((int) v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2455:
                {
                    int v_ = getStyle();
                    w.key(2455);
                    w.write((int) v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2457:
                {
                    Transform v_ = getTransform();
                    dev.equo.swt.WireObject o_ = (v_ == null || v_.isDisposed() ? null : ((DartTransform) v_.getImpl()).getValue());
                    if (o_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2457);
                    w.object(o_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2441:
                {
                    Path v_ = getClippingText();
                    dev.equo.swt.WireObject o_ = (v_ == null || v_.isDisposed() ? null : ((DartPath) v_.getImpl()).getValue());
                    if (o_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2441);
                    w.object(o_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2450:
                {
                    float v_ = getLineDashOffset();
                    w.key(2450);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2437:
                {
                    float v_ = getBufferScale();
                    w.key(2437);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2458:
                {
                    float v_ = getBufferScaleY();
                    w.key(2458);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2456:
                {
                    Boolean v_ = getThemedCanvas();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2456);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2459:
                {
                    Boolean v_ = getKeepDataColors();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    w.key(2459);
                    w.write(v_);
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2446:
                {
                    RGB[] v_ = getHoverFills();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    if (v_.length == 0)
                        return dev.equo.swt.WidgetWire.AT_EMPTY;
                    w.key(2446);
                    {
                        RGB[] a_ = v_;
                        if (a_ == null)
                            w.listSize(-1);
                        else {
                            w.listSize(a_.length);
                            for (RGB e_ : a_) w.write(e_);
                        }
                    }
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
            case 2454:
                {
                    RGB[] v_ = getSelectionFills();
                    if (v_ == null)
                        return dev.equo.swt.WidgetWire.AT_ZERO;
                    if (v_.length == 0)
                        return dev.equo.swt.WidgetWire.AT_EMPTY;
                    w.key(2454);
                    {
                        RGB[] a_ = v_;
                        if (a_ == null)
                            w.listSize(-1);
                        else {
                            w.listSize(a_.length);
                            for (RGB e_ : a_) w.write(e_);
                        }
                    }
                    return dev.equo.swt.WidgetWire.WRITTEN;
                }
        }
        return super.writeWireWhole(w, key);
    }

    private static final int[] wireKeys_ = dev.equo.swt.WidgetWire.concat(VResource.allWireKeys_(), new int[] { 2432, 2433, 2434, 2435, 2436, 2438, 2439, 2440, 2442, 2443, 2444, 2445, 2447, 2448, 2449, 2451, 2452, 2453, 2455, 2457, 2441, 2450, 2437, 2458, 2456, 2459, 2446, 2454 });

    protected static int[] allWireKeys_() {
        return wireKeys_;
    }

    @Override
    public int[] wireKeys() {
        return wireKeys_;
    }

    @Override
    public boolean wireAlways(int key) {
        switch(key) {
            case 2455:
                return true;
        }
        return super.wireAlways(key);
    }

    @Override
    public boolean wireKeepsEmpty(int key) {
        return super.wireKeepsEmpty(key);
    }
}
