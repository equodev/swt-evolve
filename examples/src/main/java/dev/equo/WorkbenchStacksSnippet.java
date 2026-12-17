package dev.equo;

import dev.equo.swt.Config;
import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.CTabFolder;
import org.eclipse.swt.custom.CTabItem;
import org.eclipse.swt.custom.SashForm;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.ImageLoader;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Tree;
import org.eclipse.swt.widgets.TreeItem;

/**
 * View stacks laid out the way an Eclipse workbench lays them out: bordered folders in sash forms
 * with a few pixels of sash between them and a margin round the whole area. Each folder's tab-row
 * line ends at its own page.
 *
 * <p>Set the environment variable {@code SNIPPET_NATIVE} to run it on native SWT, and
 * {@code SNIPPET_SHOT=<file.png>} to save the shell's rendering there once it is laid out.
 */
public class WorkbenchStacksSnippet {

    public static void main(String[] args) {
        if (System.getenv("SNIPPET_NATIVE") != null) Config.defaultToEclipse();
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Workbench stacks");
        FillLayout layout = new FillLayout();
        layout.marginWidth = 2;
        layout.marginHeight = 2;
        shell.setLayout(layout);

        SashForm columns = new SashForm(shell, SWT.HORIZONTAL);
        columns.setSashWidth(4);
        stack(columns, "Project Explorer");
        SashForm rows = new SashForm(columns, SWT.VERTICAL);
        rows.setSashWidth(4);
        stack(rows, "Outline");
        stack(rows, "Problems");
        columns.setWeights(1, 2);

        shell.setSize(640, 420);
        String shot = System.getenv("SNIPPET_SHOT");
        if (shot != null) {
            // Rendered without opening the window.
            shell.layout(true, true);
            save(shell, shot);
            display.dispose();
            return;
        }
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    private static void stack(org.eclipse.swt.widgets.Composite parent, String title) {
        CTabFolder folder = new CTabFolder(parent, SWT.BORDER);
        CTabItem item = new CTabItem(folder, SWT.CLOSE);
        item.setText(title);
        Tree tree = new Tree(folder, SWT.NONE);
        new TreeItem(tree, SWT.NONE).setText("project");
        item.setControl(tree);
        new CTabItem(folder, SWT.CLOSE).setText("Tasks");
        folder.setSelection(0);
    }

    private static void save(Shell shell, String path) {
        var size = shell.getClientArea();
        Image image = new Image(shell.getDisplay(), size.width, size.height);
        GC gc = new GC(image);
        shell.print(gc);
        gc.dispose();
        ImageData data = image.getImageData();
        ImageLoader loader = new ImageLoader();
        loader.data = new ImageData[] {data};
        loader.save(path, SWT.IMAGE_PNG);
        image.dispose();
        System.out.println("SNIPPET_SHOT saved " + path);
    }
}
