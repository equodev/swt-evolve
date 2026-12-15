package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Table;
import org.eclipse.swt.widgets.TableColumn;
import org.eclipse.swt.widgets.TableItem;
import org.eclipse.ui.forms.widgets.FormToolkit;
import org.eclipse.ui.forms.widgets.Section;

/**
 * The grounds an application chooses for the light variant: a Forms section whose title bar is an
 * image drawn once, and an owner-drawn Table whose alternate rows have a near-white background.
 * Pick a dark theme in the palette: the title bar and every row turn dark with their text legible,
 * and a light pick brings them back.
 *
 * <pre>
 * JAVA_TOOL_OPTIONS="-Dswt.evolve.show_theme_color_palette=true -Dswt.evolve.force_theme=light" \
 *   ./gradlew :ee-flutter:runWebExample -PmainClass=dev.equo.ThemePickAppGroundsSnippet
 * </pre>
 */
public class ThemePickAppGroundsSnippet {

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Theme pick and the application's grounds");
        build(shell);
        shell.setSize(460, 420);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    /** The snippet's content in {@code parent}; the gallery hosts it too. */
    public static void build(Composite parent) {
        Display display = parent.getDisplay();
        parent.setLayout(new GridLayout(1, false));
        FormToolkit toolkit = new FormToolkit(display);
        Color alternate = new Color(display, 249, 249, 249);

        Section section = toolkit.createSection(parent, Section.TITLE_BAR | Section.EXPANDED);
        section.setText("Ingredients");
        section.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));

        Table table = new Table(section, SWT.FULL_SELECTION | SWT.BORDER);
        table.setHeaderVisible(true);
        // Owner-drawn, as a JFace viewer with a styled label provider makes it.
        table.addListener(SWT.EraseItem, e -> e.detail &= ~SWT.FOREGROUND);
        table.addListener(SWT.PaintItem, e -> {
            TableItem item = (TableItem) e.item;
            e.gc.drawText(item.getText(e.index), e.x + 4, e.y + 4, true);
        });
        for (String title : new String[] {"Amount", "Ingredient"}) {
            TableColumn column = new TableColumn(table, SWT.NONE);
            column.setText(title);
            column.setWidth(160);
        }
        String[][] rows = {{"1 cup", "flour"}, {"2 cups", "milk"}, {"3", "eggs"}, {"1 pinch", "salt"}};
        for (int i = 0; i < rows.length; i++) {
            TableItem item = new TableItem(table, SWT.NONE);
            item.setText(rows[i]);
            if (i % 2 == 1) {
                for (int column = 0; column < rows[i].length; column++) item.setBackground(column, alternate);
            }
        }
        section.setClient(table);
        section.addDisposeListener(e -> {
            toolkit.dispose();
            alternate.dispose();
        });
    }
}
