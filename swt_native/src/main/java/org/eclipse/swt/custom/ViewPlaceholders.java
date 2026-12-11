package org.eclipse.swt.custom;

import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.widgets.Display;

import java.util.ArrayList;
import java.util.List;

/**
 * Keeps one placeholder per shared view in a perspective while the view is dragged.
 *
 * <p>A perspective can hold a second, hidden placeholder for a view it shows: the Plug-in
 * Development perspective has two for the Project Explorer in the same stack. e4 finds a view's
 * placeholder by taking the first one in model order ({@code ModelServiceImpl.findPlaceholderFor}),
 * so once the visible one is dropped in a stack that comes later, activating the view (which every
 * drop does) renders the hidden twin in the old stack and the view's content moves back there.
 * The hidden twins show nothing and are dropped when the drag starts.
 *
 * <p>e4 is not a dependency: the model is read by reflection, as the view rails read it.
 */
final class ViewPlaceholders {

    private static final String DATA_KEY = ViewPlaceholders.class.getName();

    private ViewPlaceholders() {
    }

    /** Before the drag that starts at {@code (x, y)} of {@code folder}: its view's hidden twins go. */
    static void dragStarting(DartCTabFolder folder, int x, int y) {
        CTabItem item = CTabFolderHelper.itemAt(folder, new Point(x, y));
        if (item == null) return;
        Object element = item.getData(ViewRails.MODEL_ELEMENT);
        if (element == null) return;
        ViewRails.Model model = model(folder.getApi().getDisplay());
        if (!model.is(element, "MPlaceholder")) return;
        Object ref = model.call(element, "getRef");
        Object perspective = enclosing(model, element, "MPerspective");
        if (ref == null || perspective == null) return;
        List<Object> twins = new ArrayList<>();
        collectHiddenTwins(model, perspective, element, ref, twins);
        for (Object twin : twins) {
            Object parent = model.call(twin, "getParent");
            Object children = parent == null ? null : model.call(parent, "getChildren");
            if (children instanceof List) ((List<?>) children).remove(twin);
        }
    }

    private static void collectHiddenTwins(ViewRails.Model model, Object element, Object placeholder, Object ref,
            List<Object> twins) {
        if (element != placeholder && model.is(element, "MPlaceholder")) {
            if (model.call(element, "getRef") == ref && Boolean.FALSE.equals(model.call(element, "isToBeRendered")))
                twins.add(element);
            return;
        }
        // A perspective's detached windows are in getWindows, not among its children.
        for (String list : new String[] {"getChildren", "getWindows"}) {
            Object children = model.call(element, list);
            if (!(children instanceof List)) continue;
            for (Object child : (List<?>) children) collectHiddenTwins(model, child, placeholder, ref, twins);
        }
    }

    private static Object enclosing(ViewRails.Model model, Object element, String type) {
        for (Object e = element; e != null; e = model.call(e, "getParent")) {
            if (model.is(e, type)) return e;
        }
        return null;
    }

    /** The display's model reader, kept as its data: the session's, as the display is. */
    private static ViewRails.Model model(Display display) {
        Object held = display.getData(DATA_KEY);
        if (held instanceof ViewRails.Model) return (ViewRails.Model) held;
        ViewRails.Model model = new ViewRails.Model();
        display.setData(DATA_KEY, model);
        return model;
    }
}
