package dev.equo.jface;

import org.eclipse.jface.viewers.DelegatingStyledCellLabelProvider;
import org.eclipse.jface.viewers.DelegatingStyledCellLabelProvider.IStyledLabelProvider;
import org.eclipse.jface.viewers.ITreeContentProvider;
import org.eclipse.jface.viewers.LabelProvider;
import org.eclipse.jface.viewers.StyledString;
import org.eclipse.jface.viewers.TreeViewer;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;

/**
 * A lazily filled TreeViewer whose labels are drawn by a {@link DelegatingStyledCellLabelProvider},
 * as a workbench navigator draws its folders and files. Expanding, collapsing and expanding a folder
 * again should show its children's labels in the same weight from the first frame.
 */
public class StyledTreeExpandSnippet {

    record Node(String name, int depth) {
    }

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Styled tree expand");
        shell.setLayout(new FillLayout());

        TreeViewer viewer = new TreeViewer(shell, SWT.BORDER | SWT.MULTI);
        viewer.setContentProvider(new ITreeContentProvider() {
            @Override
            public Object[] getElements(Object input) {
                return children(new Node("project", 0));
            }

            @Override
            public Object[] getChildren(Object parent) {
                return children((Node) parent);
            }

            @Override
            public Object getParent(Object element) {
                return null;
            }

            @Override
            public boolean hasChildren(Object element) {
                return ((Node) element).depth() < 3 && !((Node) element).name().endsWith(".c");
            }

            private Object[] children(Node parent) {
                Object[] children = new Object[6];
                for (int i = 0; i < 3; i++) {
                    children[i] = new Node(parent.name() + "-folder" + i, parent.depth() + 1);
                    children[i + 3] = new Node("file" + i + ".c", parent.depth() + 1);
                }
                return children;
            }
        });
        Image folder = icon(display, SWT.COLOR_DARK_YELLOW);
        Image file = icon(display, SWT.COLOR_DARK_BLUE);
        viewer.setLabelProvider(new DelegatingStyledCellLabelProvider(new Styled(folder, file)));
        viewer.setInput(new Object());

        shell.setSize(420, 480);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        folder.dispose();
        file.dispose();
        display.dispose();
    }

    private static Image icon(Display display, int color) {
        Image image = new Image(display, 16, 16);
        GC gc = new GC(image);
        gc.setBackground(display.getSystemColor(color));
        gc.fillRoundRectangle(1, 3, 14, 11, 4, 4);
        gc.dispose();
        return image;
    }

    static final class Styled extends LabelProvider implements IStyledLabelProvider {
        private final Image folder;
        private final Image file;

        Styled(Image folder, Image file) {
            this.folder = folder;
            this.file = file;
        }

        @Override
        public Image getImage(Object element) {
            return ((Node) element).name().endsWith(".c") ? file : folder;
        }

        @Override
        public StyledString getStyledText(Object element) {
            Node node = (Node) element;
            StyledString text = new StyledString(node.name());
            if (!node.name().endsWith(".c")) text.append("  [main]", StyledString.DECORATIONS_STYLER);
            return text;
        }
    }
}
