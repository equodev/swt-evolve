package dev.equo.jface;

import dev.equo.swt.Config;
import java.io.File;
import java.net.URL;

import org.eclipse.jface.resource.ImageDescriptor;
import org.eclipse.jface.viewers.ArrayContentProvider;
import org.eclipse.jface.viewers.ColumnLabelProvider;
import org.eclipse.jface.viewers.TableViewer;
import org.eclipse.jface.viewers.TableViewerColumn;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.ImageLoader;
import org.eclipse.swt.graphics.PaletteData;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.TableItem;

/**
 * A TableViewer whose first column is a narrow (24 px), centered, image-only cell, as check-mark
 * columns drawn with icons usually are; the second column shows the same image beside text and the
 * third the same image alone in a 48 px centered column. The icons
 * are loaded through ImageDescriptor from files in three encodings: an indexed (palette) PNG with a
 * transparent index, a GIF, and an RGBA PNG.
 *
 * Every cell that holds an image should paint it. The console prints, per row, the image each
 * TableItem holds for columns 0 and 1 and its bounds.
 */
public class TableViewerImageOnlyColumnSnippet {

    static File write(File dir, String name, ImageData data, int format) {
        ImageLoader loader = new ImageLoader();
        loader.data = new ImageData[] { data };
        File f = new File(dir, name);
        loader.save(f.getAbsolutePath(), format);
        return f;
    }

    /** A 16x16 check mark on a transparent background, 8-bit indexed. */
    static ImageData indexedCheck() {
        PaletteData palette = new PaletteData(new RGB[] { new RGB(255, 255, 255), new RGB(0, 128, 0) });
        ImageData d = new ImageData(16, 16, 8, palette);
        d.transparentPixel = 0;
        for (int i = 0; i < 6; i++) {
            d.setPixel(3 + i, 7 + i, 1);
            d.setPixel(3 + i, 8 + i, 1);
        }
        for (int i = 0; i < 8; i++) {
            d.setPixel(8 + i, 12 - i, 1);
            d.setPixel(8 + i, 13 - i, 1);
        }
        return d;
    }

    /** The same check mark, 32-bit with an alpha channel. */
    static ImageData rgbaCheck() {
        ImageData src = indexedCheck();
        ImageData d = new ImageData(16, 16, 32, new PaletteData(0xFF00, 0xFF0000, 0xFF000000));
        for (int y = 0; y < 16; y++)
            for (int x = 0; x < 16; x++) {
                boolean on = src.getPixel(x, y) == 1;
                d.setPixel(x, y, on ? d.palette.getPixel(new RGB(0, 128, 0)) : 0);
                d.setAlpha(x, y, on ? 255 : 0);
            }
        return d;
    }

    public static void main(String[] args) throws Exception {
        Config.useEquo(org.eclipse.swt.widgets.Table.class);
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Table images by encoding");
        shell.setLayout(new FillLayout());

        File dir = File.createTempFile("tableimg", "");
        dir.delete();
        dir.mkdirs();
        URL indexedPng = write(dir, "mark-indexed.png", indexedCheck(), SWT.IMAGE_PNG).toURI().toURL();
        URL gif = write(dir, "mark.gif", indexedCheck(), SWT.IMAGE_GIF).toURI().toURL();
        URL rgbaPng = write(dir, "mark-rgba.png", rgbaCheck(), SWT.IMAGE_PNG).toURI().toURL();
        String[] names = { "indexed PNG", "GIF", "RGBA PNG" };
        Image[] images = {
                ImageDescriptor.createFromURL(indexedPng).createImage(),
                ImageDescriptor.createFromURL(gif).createImage(),
                ImageDescriptor.createFromURL(rgbaPng).createImage() };

        TableViewer viewer = new TableViewer(shell, SWT.FULL_SELECTION | SWT.BORDER);
        viewer.getTable().setHeaderVisible(true);
        viewer.setContentProvider(ArrayContentProvider.getInstance());

        TableViewerColumn check = new TableViewerColumn(viewer, SWT.CENTER, 0);
        check.getColumn().setWidth(24);
        check.setLabelProvider(new ColumnLabelProvider() {
            @Override public String getText(Object e) { return ""; }
            @Override public Image getImage(Object e) { return images[(Integer) e]; }
        });
        TableViewerColumn name = new TableViewerColumn(viewer, SWT.LEFT);
        name.getColumn().setText("Name");
        name.getColumn().setWidth(200);
        name.setLabelProvider(new ColumnLabelProvider() {
            @Override public String getText(Object e) { return names[(Integer) e]; }
            @Override public Image getImage(Object e) { return images[(Integer) e]; }
        });
        TableViewerColumn wide = new TableViewerColumn(viewer, SWT.CENTER);
        wide.getColumn().setText("Wide");
        wide.getColumn().setWidth(48);
        wide.setLabelProvider(new ColumnLabelProvider() {
            @Override public String getText(Object e) { return ""; }
            @Override public Image getImage(Object e) { return images[(Integer) e]; }
        });
        viewer.setInput(new Integer[] { 0, 1, 2 });

        shell.setSize(360, 200);
        shell.open();
        display.timerExec(1500, () -> {
            for (TableItem item : viewer.getTable().getItems()) {
                Image i0 = item.getImage(0), i1 = item.getImage(1);
                System.out.println("ROW " + item.getText(1) + ": col0 image=" + (i0 != null ? i0.getBounds() : null)
                        + " depth=" + (i0 != null ? i0.getImageData().depth : -1)
                        + " col0 bounds=" + item.getImageBounds(0)
                        + " | col1 image=" + (i1 != null ? i1.getBounds() : null)
                        + " col1 bounds=" + item.getImageBounds(1)
                        + " | col2 bounds=" + item.getImageBounds(2));
            }
        });
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch())
                display.sleep();
        }
        display.dispose();
    }
}
