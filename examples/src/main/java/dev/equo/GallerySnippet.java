package dev.equo;

import java.io.IOException;
import java.io.InputStream;
import java.net.URISyntaxException;
import java.net.URL;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;

import dev.equo.swt.Config;
import org.eclipse.swt.SWT;
import org.eclipse.swt.browser.Browser;
import org.eclipse.swt.browser.LocationListener;
import org.eclipse.swt.custom.CCombo;
import org.eclipse.swt.custom.CLabel;
import org.eclipse.swt.custom.CTabFolder;
import org.eclipse.swt.custom.CTabItem;
import org.eclipse.swt.custom.SashForm;
import org.eclipse.swt.custom.ScrolledComposite;
import org.eclipse.swt.custom.StyledText;
import org.eclipse.swt.custom.TableEditor;
import org.eclipse.swt.events.MouseAdapter;
import org.eclipse.swt.events.MouseEvent;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.graphics.TextLayout;
import org.eclipse.swt.graphics.TextStyle;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.layout.RowData;
import org.eclipse.swt.layout.RowLayout;
import org.eclipse.swt.widgets.*;

import static org.eclipse.swt.events.SelectionListener.widgetDefaultSelectedAdapter;
import static org.eclipse.swt.events.SelectionListener.widgetSelectedAdapter;

/**
 * One page with a representative instance of every Semantics-tagged widget, for visual
 * inspection and as a single stable Playwright target. Config.forceEquo() renders
 * everything through Flutter, including widgets not in the default equoEnabled set
 * (Group, TabFolder, ExpandBar, CoolBar).
 *
 * Laid out as a 2-column grid (not a ScrolledComposite) so the whole thing fits a normal
 * browser window without needing scroll — a ScrolledComposite's content sizing currently
 * breaks when the Display resizes down to a real (smaller than requested) browser viewport;
 * content disappears instead of becoming scrollable. That's a real bug worth fixing
 * separately; this snippet just sidesteps it.
 *
 * Deliberately has no shell.setSize(): an SWT Shell with x=0,y=0 tracks the Display's bounds
 * (see SwtFlutterBridgeWeb#resizeMainShells), which on web *is* the real browser viewport — so
 * the Shell already sizes itself to whatever window it's opened in. Each section instead caps
 * its own width (SECTION_WIDTH) since GridLayout would otherwise size every column to its
 * content's uncompressed preferred width, which easily exceeds the actual window.
 */
public class GallerySnippet {

    /** Text of the Text inside the hidden Canvas; a scenario checks it never paints. */
    private static final String HIDDEN_CANVAS_CHILD_TEXT = "Hidden canvas child";

    /** Baseline text of the editable Combo, restored by the "Reset Gallery" listener. */
    private static final String EDITABLE_COMBO_BASELINE = "Typed A";

    /** Baseline Value cells of the OwnerDraw Table, restored by the "Reset Gallery" listener. */
    private static final String[] OWNER_DRAW_BASELINE = {"alpha", "beta"};

    /** The OwnerDraw Table's Source cells, drawn only in SWT.PaintItem; the last one in grey. */
    private static final String[] OWNER_DRAW_SOURCES = {"app", "library"};

    /** Hint of the identifier-validating Text, which starts empty. */
    private static final String IDENTIFIER_TEXT_MESSAGE = "Identifier";

    /**
     * How long the identifier Text's VerifyListener takes over each keystroke: longer than the
     * E2E driver's 80 ms between keystrokes, so a typed word outruns its verdicts, and short
     * enough that a short word's verdicts all arrive before the client stops waiting (400 ms).
     */
    private static final long IDENTIFIER_VERIFY_DELAY_MS = 100;

    /** First line of the MULTI Text without WRAP: several times its width, and with no descenders. */
    private static final String NO_WRAP_LONG_LINE =
            "This line is much too wide to fit inside the field and thus it must stick out at the end";
    /** The MULTI Text without WRAP: Text.DELIMITER and an application's own "\r\n" after it. */
    private static final String NO_WRAP_TEXT = NO_WRAP_LONG_LINE + Text.DELIMITER + "Second line\r\n";

    public static void main(String[] args) throws IOException {
        Config.forceEquo();

        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Equo SWT Gallery");

        Composite root = shell;
        root.setLayout(new GridLayout(2, true));

        GridData fillH = new GridData(SWT.FILL, SWT.CENTER, true, false);

        // The E2E suite's row, filled in below: on top, so it stays in a window sized for a snippet.
        Composite resetRow = new Composite(root, SWT.NONE);
        GridLayout resetRowLayout = new GridLayout(2, false);
        resetRowLayout.marginWidth = resetRowLayout.marginHeight = 0;
        resetRow.setLayout(resetRowLayout);
        GridData resetRowData = new GridData(SWT.FILL, SWT.CENTER, true, false);
        resetRowData.horizontalSpan = 2;
        resetRow.setLayoutData(resetRowData);

        // Status — the only observable signal for widgets below that have no other Dart-side
        // state of their own to check (a plain push Button, a ToolItem, a column header): each
        // of their listeners updates this text, which the E2E suite reads back instead of just
        // asserting "didn't throw".
        Label status = new Label(root, SWT.NONE);
        status.setText("Status: (no interaction yet)");
        GridData statusData = new GridData(SWT.FILL, SWT.CENTER, true, false);
        statusData.horizontalSpan = 2;
        status.setLayoutData(statusData);

        // Menu bar: its drop-downs report Show, Hide and selection on the status Label. Its title
        // mnemonics must not collide with the gallery's control mnemonics (P, O, M).
        Menu menuBar = new Menu(shell, SWT.BAR);
        shell.setMenuBar(menuBar);
        String[][] barMenus = { { "&File", "New File", "Save File" }, { "&Edit", "Cut Text", "Copy Text" } };
        for (String[] barMenu : barMenus) {
            String title = barMenu[0].substring(1);
            MenuItem titleItem = new MenuItem(menuBar, SWT.CASCADE);
            titleItem.setText(barMenu[0]);
            Menu dropDown = new Menu(shell, SWT.DROP_DOWN);
            titleItem.setMenu(dropDown);
            dropDown.addListener(SWT.Show, e -> status.setText(title + " menu shown"));
            dropDown.addListener(SWT.Hide, e -> status.setText(title + " menu hidden"));
            for (int i = 1; i < barMenu.length; i++) {
                String entry = barMenu[i];
                MenuItem item = new MenuItem(dropDown, SWT.PUSH);
                item.setText(entry);
                item.addSelectionListener(widgetSelectedAdapter(e -> status.setText(entry + " selected")));
            }
        }

        // Keyboard shortcut. Eclipse RCP apps dispatch command shortcuts through a global Display key
        // filter (org.eclipse.ui's WorkbenchKeyboard adds Display.addFilter(SWT.KeyDown/Traverse, ...)),
        // NOT MenuItem.setAccelerator. A Flutter-originated KeyDown already flows through the SWT event
        // machinery into Display.filterEvent, so this filter fires exactly as it would in a native SWT
        // app, with no custom dispatch. It writes the shared status Label as the E2E-observable signal.
        // SWT.MOD1 resolves to CTRL on the web/desk backend (its platform is not "cocoa"), so the
        // shortcut is Ctrl+S there.
        display.addFilter(SWT.KeyDown, e -> {
            if ((e.stateMask & SWT.MOD1) != 0 && Character.toLowerCase(e.keyCode) == 's') {
                status.setText("Ctrl+S command triggered");
                e.doit = false;
            }
        });
        // Eclipse also dispatches command key bindings through a Display SWT.Traverse filter (and
        // TraverseListeners observe traversal keys). Traversal (Tab/arrows/Esc/Enter/Page) is derived
        // from the forwarded KeyDown on the Java side — this filter is the E2E-observable proof.
        display.addFilter(SWT.Traverse, e -> {
            if (e.detail == SWT.TRAVERSE_ESCAPE) {
                status.setText("Escape traverse received");
            }
        });

        // Button
        Group buttonGroup = section(root, "Button");
        buttonGroup.setLayout(new RowLayout(SWT.HORIZONTAL));
        Button push = new Button(buttonGroup, SWT.PUSH);
        // "&Push" registers 'P' as the button's mnemonic (the '&' is stripped from the visible text).
        // Alt+P then activates it from anywhere in the shell — see KeyboardShortcutTest.
        push.setText("&Push");
        // The status names the mouse events before the selection: "Push pressed, released, clicked"
        // for a mouse click, "Push clicked" for the mnemonic.
        StringBuilder pushMouse = new StringBuilder();
        push.addListener(SWT.MouseDown, e -> pushMouse.replace(0, pushMouse.length(), "pressed, "));
        push.addListener(SWT.MouseUp, e -> pushMouse.append("released, "));
        push.addSelectionListener(widgetSelectedAdapter(e -> {
            String text = "Push " + pushMouse + "clicked";
            pushMouse.setLength(0);
            System.out.println(text);
            status.setText(text);
        }));
        Button check = new Button(buttonGroup, SWT.CHECK);
        check.setText("Check");
        check.addSelectionListener(widgetSelectedAdapter(e -> System.out.println("Check: " + check.getSelection())));
        Button radioA = new Button(buttonGroup, SWT.RADIO);
        radioA.setText("Radio A");
        Button radioB = new Button(buttonGroup, SWT.RADIO);
        radioB.setText("Radio B");
        Button toggle = new Button(buttonGroup, SWT.TOGGLE);
        toggle.setText("Toggle");

        // Label / Link
        Group labelGroup = section(root, "Label / Link");
        labelGroup.setLayout(new RowLayout(SWT.HORIZONTAL));
        Label label = new Label(labelGroup, SWT.NONE);
        label.setText("A plain label");
        // Taller than its text, which every native draws from the top of the bounds.
        Label tallLabel = new Label(labelGroup, SWT.WRAP);
        tallLabel.setText("Text from the top");
        tallLabel.setLayoutData(new RowData(120, 90));
        // Mixed anchor + plain text: "Click" is the tappable anchor, " not-this" is plain
        // text that must NOT trigger it — proves per-span hit-testing, not just "the widget".
        Link link = new Link(labelGroup, SWT.NONE);
        link.setText("<a href=\"https://equo.dev\">Click</a> not-this");
        // Counted, so a scenario proves a click did not reach the link by the count the next one reads.
        int[] linkClicks = {0};
        link.addSelectionListener(widgetSelectedAdapter(e -> status.setText("Link clicked: " + e.text + " (" + ++linkClicks[0] + ")")));
        // A Link whose anchor label and plain tail both carry SWT mnemonic markers ('&'):
        // SWT strips them for display, so the rendered text must read "Open equo.dev and more"
        // with no literal '&'. The href keeps its raw value.
        Link mnemonicLink = new Link(labelGroup, SWT.NONE);
        mnemonicLink.setText("<a href=\"https://equo.dev\">&Open equo.dev</a> and &more");

        // Text / StyledText
        Group textGroup = section(root, "Text / StyledText");
        textGroup.setLayout(new GridLayout(1, false));
        Text text = new Text(textGroup, SWT.BORDER);
        text.setText("Editable text field");
        text.setLayoutData(fillH);
        StyledText styledText = new StyledText(textGroup, SWT.BORDER | SWT.MULTI | SWT.V_SCROLL);
        styledText.setText("Multi-line\nstyled text\nwith several lines.");
        styledText.addModifyListener(e -> status.setText("StyledText modified"));
        GridData styledTextData = new GridData(SWT.FILL, SWT.CENTER, true, false);
        styledTextData.heightHint = 60;
        styledText.setLayoutData(styledTextData);
        // Validates every keystroke as an identifier, slowly enough that a fast burst is typed
        // before its first verdicts arrive: each keystroke must still land, and only the
        // rejected ones must be dropped.
        Text identifierText = new Text(textGroup, SWT.BORDER);
        identifierText.setMessage(IDENTIFIER_TEXT_MESSAGE);
        identifierText.setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));
        identifierText.addVerifyListener(e -> {
            try {
                Thread.sleep(IDENTIFIER_VERIFY_DELAY_MS);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
            }
            for (char c : e.text.toCharArray()) {
                if (!Character.isJavaIdentifierPart(c)) {
                    e.doit = false;
                    return;
                }
            }
        });
        identifierText.addModifyListener(e -> status.setText("Identifier: " + identifierText.getText()));
        // Without WRAP, the long line stays one line and runs past the right edge.
        Text noWrapText = new Text(textGroup, SWT.BORDER | SWT.MULTI | SWT.H_SCROLL | SWT.V_SCROLL);
        noWrapText.setText(NO_WRAP_TEXT);
        GridData noWrapData = new GridData(SWT.BEGINNING, SWT.CENTER, false, false);
        noWrapData.widthHint = 160;
        noWrapData.heightHint = 60;
        noWrapText.setLayoutData(noWrapData);
        noWrapText.addModifyListener(e -> status.setText("No-WRAP line breaks: " + lineBreaksOf(noWrapText.getText())));

        // Combo / CCombo / List
        Group selectGroup = section(root, "Combo / CCombo / List");
        selectGroup.setLayout(new RowLayout(SWT.HORIZONTAL));
        Combo combo = new Combo(selectGroup, SWT.READ_ONLY);
        combo.setItems("Combo A", "Combo B", "Combo C");
        combo.select(0);
        // The editable counterpart: a read-only Combo never reaches the text-entry path, so
        // without this instance nothing exercises a Combo's Modify event.
        Combo editableCombo = new Combo(selectGroup, SWT.DROP_DOWN);
        editableCombo.setItems("Typed A", "Typed B");
        editableCombo.setText(EDITABLE_COMBO_BASELINE);
        editableCombo.addModifyListener(e -> status.setText("Combo modified: " + editableCombo.getText()));
        CCombo ccombo = new CCombo(selectGroup, SWT.BORDER);
        ccombo.setItems(new String[] {"CCombo A", "CCombo B", "CCombo C"});
        // Per-item tooltips delivered via setData (issue #610).
        ccombo.setData("org.eclipse.swt.custom.CCombo.itemToolTips",
                new String[] {"<p>Tooltip for A</p>", "<p>Tooltip for B</p>", "<p>Tooltip for C</p>"});
        ccombo.select(0);
        List list = new List(selectGroup, SWT.BORDER | SWT.SINGLE);
        list.setItems(new String[] {"List item 1", "List item 2", "List item 3"});
        list.addSelectionListener(widgetDefaultSelectedAdapter(e -> status.setText("List item default-selected")));
        // H_SCROLL lists: one at its preferred size, one narrower than its item, which scrolls sideways.
        List sizedList = new List(selectGroup, SWT.BORDER | SWT.SINGLE | SWT.H_SCROLL | SWT.V_SCROLL);
        sizedList.setItems(new String[] {"Short", "The Longest String"});
        List narrowList = new List(selectGroup, SWT.BORDER | SWT.SINGLE | SWT.H_SCROLL | SWT.V_SCROLL);
        narrowList.setItems(new String[] {"An item wider than its list"});
        narrowList.setLayoutData(new RowData(80, SWT.DEFAULT));

        // Table
        Group tableGroup = section(root, "Table");
        tableGroup.setLayout(new FillLayout());
        GridData tableData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        tableData.widthHint = SECTION_WIDTH;
        tableData.heightHint = 100;
        tableGroup.setLayoutData(tableData);
        Table table = new Table(tableGroup, SWT.BORDER | SWT.FULL_SELECTION);
        table.setHeaderVisible(true);
        table.setLinesVisible(true);
        // The columns are wider than the section, so the table scrolls sideways.
        String[] columnNames = {"Name", "Role", "Known for"};
        int[] columnWidths = {150, 150, 500};
        for (int i = 0; i < columnNames.length; i++) {
            String col = columnNames[i];
            TableColumn c = new TableColumn(table, SWT.NONE);
            c.setText(col);
            c.setWidth(columnWidths[i]);
            c.addSelectionListener(widgetSelectedAdapter(e -> status.setText(col + " column clicked")));
        }
        String[][] rows = {{"Ada", "Engineer", "Analytical Engine notes"}, {"Grace", "Admiral", "COBOL"},
                {"Linus", "Maintainer", "Linux kernel"}};
        for (String[] row : rows) {
            TableItem ti = new TableItem(table, SWT.NONE);
            ti.setText(row);
        }
        // A colour the application gives one cell, the way a colour column shows its swatch.
        table.getItem(1).setBackground(1, table.getDisplay().getSystemColor(SWT.COLOR_YELLOW));
        // A colour swatch filled with a GC, as applications build one for a colour cell.
        Image swatch = new Image(display, 12, 12);
        GC swatchGc = new GC(swatch);
        swatchGc.setBackground(display.getSystemColor(SWT.COLOR_RED));
        swatchGc.fillRectangle(0, 0, 12, 12);
        swatchGc.drawRectangle(0, 0, 11, 11);
        swatchGc.dispose();
        table.getItem(rows.length - 1).setImage(swatch);
        // Only DefaultSelection (double-click) writes to status: single-click Selection is already
        // asserted directly against live Dart `selection` state, and adding a Selection listener
        // here too would make the status label race between the two events on a double-click.
        table.addSelectionListener(widgetDefaultSelectedAdapter(e -> status.setText("Table row default-selected")));

        // OwnerDraw Cells — two mechanisms the plain Table above does not reach, both of which
        // applications get through JFace (OwnerDrawLabelProvider, TableViewerEditor) and which are
        // plain SWT underneath: a cell whose content exists only as SWT.PaintItem pixels, and a
        // Text parented on the Table and overlaid on a cell to edit it.
        Group ownerDrawGroup = section(root, "OwnerDraw Cells");
        ownerDrawGroup.setLayout(new FillLayout());
        GridData ownerDrawData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        ownerDrawData.widthHint = SECTION_WIDTH;
        ownerDrawData.heightHint = 90;
        ownerDrawGroup.setLayoutData(ownerDrawData);
        Table ownerDrawTable = new Table(ownerDrawGroup, SWT.BORDER | SWT.FULL_SELECTION);
        ownerDrawTable.setHeaderVisible(true);
        ownerDrawTable.setLinesVisible(true);
        int[] ownerDrawWidths = {70, 200, 110};
        String[] ownerDrawHeaders = {"Done", "Value", "Source"};
        for (int i = 0; i < ownerDrawHeaders.length; i++) {
            TableColumn c = new TableColumn(ownerDrawTable, SWT.NONE);
            c.setText(ownerDrawHeaders[i]);
            c.setWidth(ownerDrawWidths[i]);
            c.setMoveable(true);
        }
        for (String value : OWNER_DRAW_BASELINE) {
            new TableItem(ownerDrawTable, SWT.NONE).setText(new String[] {"", value});
        }
        // The tick lives only in this paint callback, drawn as an image the way an owner-drawing
        // application does: the item carries no image of its own, so the render side has nothing
        // but what the capture takes from here.
        Image tickOn = new Image(display, 12, 12);
        GC tickOnGc = new GC(tickOn);
        tickOnGc.drawLine(2, 6, 5, 9);
        tickOnGc.drawLine(5, 9, 10, 2);
        tickOnGc.dispose();
        Image tickOff = new Image(display, 12, 12);
        GC tickOffGc = new GC(tickOff);
        tickOffGc.drawRectangle(1, 1, 9, 9);
        tickOffGc.dispose();
        boolean[] ownerDrawTicks = new boolean[OWNER_DRAW_BASELINE.length];
        // The Source column is drawn the way JFace's StyledCellLabelProvider draws a cell: a
        // TextLayout whose StyleRange carries the colour, here SWT.COLOR_GRAY for the library row.
        ownerDrawTable.addListener(SWT.PaintItem, e -> {
            if (e.index != 2) return;
            int row = ownerDrawTable.indexOf((TableItem) e.item);
            TextLayout layout = new TextLayout(display);
            layout.setText(OWNER_DRAW_SOURCES[row]);
            if (row == OWNER_DRAW_SOURCES.length - 1) {
                TextStyle grey = new TextStyle(null, display.getSystemColor(SWT.COLOR_GRAY), null);
                layout.setStyle(grey, 0, OWNER_DRAW_SOURCES[row].length() - 1);
            }
            layout.draw(e.gc, e.x + 4, e.y + 2);
            layout.dispose();
        });
        ownerDrawTable.addListener(SWT.PaintItem, e -> {
            if (e.index != 0) return;
            int row = ownerDrawTable.indexOf((TableItem) e.item);
            e.gc.drawImage(ownerDrawTicks[row] ? tickOn : tickOff, e.x + 2, e.y + 2);
        });
        ownerDrawTable.addListener(SWT.MouseDown, e -> {
            if (e.x > ownerDrawWidths[0]) return;
            TableItem item = ownerDrawTable.getItem(new Point(e.x, e.y));
            if (item == null) return;
            int row = ownerDrawTable.indexOf(item);
            ownerDrawTicks[row] = !ownerDrawTicks[row];
            ownerDrawTable.redraw();
            status.setText("OwnerDraw cell toggled to " + ownerDrawTicks[row]);
        });
        // Cell editor: a double-click puts a Text over the Value cell through a TableEditor, which
        // is the mechanism JFace's TableViewerEditor uses (it holds one internally). Held in an
        // array so the reset listener can drop a scenario's leftover editor.
        TableEditor ownerDrawCellEditor = new TableEditor(ownerDrawTable);
        ownerDrawCellEditor.grabHorizontal = true;
        Text[] cellEditor = new Text[1];
        ownerDrawTable.addListener(SWT.MouseDoubleClick, e -> {
            TableItem item = ownerDrawTable.getItem(new Point(e.x, e.y));
            if (item == null) return;
            if (cellEditor[0] != null && !cellEditor[0].isDisposed()) cellEditor[0].dispose();
            Text editor = new Text(ownerDrawTable, SWT.SINGLE);
            editor.setText(item.getText(1));
            editor.selectAll();
            editor.addListener(SWT.DefaultSelection, ev -> {
                item.setText(1, editor.getText());
                status.setText("OwnerDraw cell committed " + editor.getText());
                editor.dispose();
            });
            // A real cell editor leaves on Escape and on focus loss, and so must this one: an editor
            // left open holds the keyboard, and the gallery is one shared app the next scenario
            // types into.
            editor.addListener(SWT.FocusOut, ev -> editor.dispose());
            cellEditor[0] = editor;
            ownerDrawCellEditor.setEditor(editor, item, 1);
            editor.setFocus();
            status.setText("OwnerDraw cell editor opened");
        });

        // Pinned Columns — a CHECK table whose first column is too narrow for one row's text, so
        // that row's cell is cut off while the others fit.
        Group pinnedGroup = section(root, "Pinned Columns");
        pinnedGroup.setLayout(new FillLayout());
        GridData pinnedData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        pinnedData.widthHint = SECTION_WIDTH;
        pinnedData.heightHint = 90;
        pinnedGroup.setLayoutData(pinnedData);
        Table pinnedTable = new Table(pinnedGroup, SWT.BORDER | SWT.CHECK | SWT.FULL_SELECTION);
        pinnedTable.setHeaderVisible(true);
        pinnedTable.setLinesVisible(true);
        String[] pinnedHeaders = {"Site", "Address"};
        int[] pinnedWidths = {120, 220};
        for (int i = 0; i < pinnedHeaders.length; i++) {
            TableColumn c = new TableColumn(pinnedTable, SWT.NONE);
            c.setText(pinnedHeaders[i]);
            c.setWidth(pinnedWidths[i]);
        }
        String[][] sites = {{"Releases", "example.com/releases"},
                {"Integration builds for every platform", "example.com/integration"},
                {"Updates", "example.com/updates"}};
        for (String[] site : sites) {
            new TableItem(pinnedTable, SWT.NONE).setText(site);
        }

        // Image Column — a centred column of images with no text, a few pixels wider than its
        // 16 px images, as a JFace viewer builds a ticked/unticked column.
        Group imageColumnGroup = section(root, "Image Column");
        imageColumnGroup.setLayout(new FillLayout());
        GridData imageColumnData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        imageColumnData.widthHint = SECTION_WIDTH;
        imageColumnData.heightHint = 90;
        imageColumnGroup.setLayoutData(imageColumnData);
        Table imageColumnTable = new Table(imageColumnGroup, SWT.BORDER | SWT.FULL_SELECTION);
        imageColumnTable.setHeaderVisible(true);
        imageColumnTable.setLinesVisible(true);
        TableColumn tickColumn = new TableColumn(imageColumnTable, SWT.CENTER);
        tickColumn.setText("Tick");
        tickColumn.setWidth(24);
        TableColumn datasetColumn = new TableColumn(imageColumnTable, SWT.NONE);
        datasetColumn.setText("Dataset");
        datasetColumn.setWidth(200);
        Image tick = new Image(display, 16, 16);
        GC tickGc = new GC(tick);
        tickGc.setBackground(display.getSystemColor(SWT.COLOR_RED));
        tickGc.fillRectangle(0, 0, 16, 16);
        tickGc.dispose();
        for (String dataset : new String[] {"dataset A", "dataset B"}) {
            TableItem item = new TableItem(imageColumnTable, SWT.NONE);
            item.setImage(0, tick);
            item.setText(1, dataset);
        }

        // Tree
        Group treeGroup = section(root, "Tree");
        treeGroup.setLayout(new FillLayout());
        GridData treeData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        treeData.widthHint = SECTION_WIDTH;
        treeData.heightHint = 120;
        treeGroup.setLayoutData(treeData);
        Tree tree = new Tree(treeGroup, SWT.BORDER);
        tree.setHeaderVisible(true);
        for (String col : new String[] {"Item", "Detail"}) {
            TreeColumn c = new TreeColumn(tree, SWT.NONE);
            c.setText(col);
            c.setWidth(150);
            c.addSelectionListener(widgetSelectedAdapter(e -> status.setText(col + " column clicked")));
        }
        for (int i = 0; i < 3; i++) {
            TreeItem parent = new TreeItem(tree, SWT.NONE);
            parent.setText(new String[] {"Branch " + i, "—"});
            for (int j = 0; j < 2; j++) {
                TreeItem child = new TreeItem(parent, SWT.NONE);
                child.setText(new String[] {"Leaf " + i + "." + j, "detail"});
            }
        }
        // One branch with an image: every row keeps the icon slot it opens.
        tree.getItem(2).setImage(swatch);
        tree.getItem(0).setExpanded(true);
        reportTreeSelection(tree, status);
        tree.addSelectionListener(widgetDefaultSelectedAdapter(e ->
                status.setText("Tree item default-selected: " + ((TreeItem) e.item).getText())));
        // A context menu built again on every right-button release, as a JFace view that creates its
        // MenuManager on MouseUp does: the new Menu reaches the Tree while the old one is up.
        tree.setMenu(treeContextMenu(tree, status));
        Menu[] replacedTreeMenu = {null};
        tree.addMouseListener(new MouseAdapter() {
            @Override
            public void mouseUp(MouseEvent e) {
                if (e.button != 3) return;
                // The Menu replaced one release earlier has long closed; the one replaced now may be up.
                if (replacedTreeMenu[0] != null) replacedTreeMenu[0].dispose();
                replacedTreeMenu[0] = tree.getMenu();
                tree.setMenu(treeContextMenu(tree, status));
            }
        });

        // CTabFolder
        Group ctabGroup = section(root, "CTabFolder");
        ctabGroup.setLayout(new FillLayout());
        GridData ctabData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        ctabData.widthHint = SECTION_WIDTH;
        ctabData.heightHint = 100;
        ctabGroup.setLayoutData(ctabData);
        CTabFolder ctab = new CTabFolder(ctabGroup, SWT.BORDER);
        // "Closable" is the gallery's only SWT.CLOSE tab; "CTab 2" after it is the neighbour a wrong
        // close would hit. "Reset Gallery" recreates any tab a scenario closed.
        CTabItem[] ctabItems = new CTabItem[4];
        Text[] ctabBodies = new Text[ctabItems.length];
        Runnable restoreCTabs = () -> {
            for (int i = 0; i < ctabItems.length; i++) {
                if (ctabItems[i] != null && !ctabItems[i].isDisposed()) continue;
                if (i == CLOSABLE_TAB_INDEX) {
                    ctabItems[i] = new CTabItem(ctab, SWT.CLOSE, i);
                    ctabItems[i].setText("Closable");
                    continue;
                }
                String ctabLabel = "CTab " + (i < CLOSABLE_TAB_INDEX ? i : i - 1);
                ctabItems[i] = new CTabItem(ctab, SWT.NONE, i);
                ctabItems[i].setText(ctabLabel);
                if (ctabBodies[i] == null) {
                    ctabBodies[i] = new Text(ctab, SWT.MULTI);
                    ctabBodies[i].setText("Content for " + ctabLabel);
                }
                ctabItems[i].setControl(ctabBodies[i]);
            }
        };
        restoreCTabs.run();
        ctab.addCTabFolder2Listener(new org.eclipse.swt.custom.CTabFolder2Adapter() {
            @Override
            public void close(org.eclipse.swt.custom.CTabFolderEvent event) {
                status.setText("CTab closed: " + ((CTabItem) event.item).getText());
            }
        });
        ctab.setSelection(0);

        // TabFolder
        Group tabGroup = section(root, "TabFolder");
        tabGroup.setLayout(new FillLayout());
        GridData tabData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        tabData.widthHint = SECTION_WIDTH;
        tabData.heightHint = 100;
        tabGroup.setLayoutData(tabData);
        TabFolder tabFolder = new TabFolder(tabGroup, SWT.NONE);
        for (int i = 0; i < 3; i++) {
            TabItem item = new TabItem(tabFolder, SWT.NONE);
            item.setText("Tab " + i);
            Text body = new Text(tabFolder, SWT.MULTI);
            body.setText("Content for Tab " + i);
            item.setControl(body);
        }

        // ToolBar
        Group toolGroup = section(root, "ToolBar");
        toolGroup.setLayout(new FillLayout());
        ToolBar toolBar = new ToolBar(toolGroup, SWT.BORDER);
        for (int i = 0; i < 4; i++) {
            ToolItem item = new ToolItem(toolBar, SWT.PUSH);
            item.setText("Tool " + i);
            int toolIndex = i;
            if (i == 3) {
                item.setToolTipText("Runs tool 3");
            }
            item.addSelectionListener(widgetSelectedAdapter(e -> status.setText("Tool " + toolIndex + " clicked")));
        }
        // Style variants: the loop above only ever created SWT.PUSH items.
        ToolItem toolCheck = new ToolItem(toolBar, SWT.CHECK);
        toolCheck.setText("ToolCheck");
        toolCheck.addSelectionListener(widgetSelectedAdapter(e -> status.setText("ToolCheck: " + toolCheck.getSelection())));
        ToolItem toolRadio = new ToolItem(toolBar, SWT.RADIO);
        toolRadio.setText("ToolRadio");
        toolRadio.addSelectionListener(widgetSelectedAdapter(e -> status.setText("ToolRadio: " + toolRadio.getSelection())));
        ToolItem toolDropDown = new ToolItem(toolBar, SWT.DROP_DOWN);
        toolDropDown.setText("ToolMore");
        Menu toolDropDownMenu = new Menu(shell, SWT.POP_UP);
        for (String entry : new String[] { "More A", "More B" }) {
            MenuItem moreItem = new MenuItem(toolDropDownMenu, SWT.PUSH);
            moreItem.setText(entry);
            moreItem.addSelectionListener(widgetSelectedAdapter(e -> status.setText(entry + " selected")));
        }
        // One item with an image and the rest without: their labels still start in one column.
        toolDropDownMenu.getItem(0).setImage(new Image(display, getImagePath("synced.png")));
        MenuItem moreCascade = new MenuItem(toolDropDownMenu, SWT.CASCADE);
        moreCascade.setText("More C");
        Menu moreSubMenu = new Menu(shell, SWT.DROP_DOWN);
        moreCascade.setMenu(moreSubMenu);
        for (String entry : new String[] { "Deep 1", "Deep 2" }) {
            MenuItem deepItem = new MenuItem(moreSubMenu, SWT.PUSH);
            deepItem.setText(entry);
            deepItem.addSelectionListener(widgetSelectedAdapter(e -> status.setText(entry + " selected")));
        }
        toolDropDown.addSelectionListener(widgetSelectedAdapter(e -> {
            if (e.detail == SWT.ARROW) {
                // A DROP_DOWN ToolItem only reports the arrow click; placing and showing the menu
                // under the item is the application's job, so the gallery uses the same idiom
                // every SWT application does.
                Rectangle itemBounds = toolDropDown.getBounds();
                toolDropDownMenu.setLocation(
                        toolBar.toDisplay(itemBounds.x, itemBounds.y + itemBounds.height));
                toolDropDownMenu.setVisible(true);
                status.setText("ToolMore arrow clicked");
            } else {
                status.setText("ToolMore clicked");
            }
        }));

        // ExpandBar
        Group expandGroup = section(root, "ExpandBar");
        expandGroup.setLayout(new FillLayout());
        GridData expandData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        expandData.widthHint = SECTION_WIDTH;
        expandData.heightHint = 140;
        expandGroup.setLayoutData(expandData);
        ExpandBar expandBar = new ExpandBar(expandGroup, SWT.NONE);
        expandBar.addExpandListener(new org.eclipse.swt.events.ExpandAdapter() {
            @Override
            public void itemExpanded(org.eclipse.swt.events.ExpandEvent e) {
                status.setText(((ExpandItem) e.item).getText() + " expanded");
            }

            @Override
            public void itemCollapsed(org.eclipse.swt.events.ExpandEvent e) {
                status.setText(((ExpandItem) e.item).getText() + " collapsed");
            }
        });
        for (int i = 0; i < 2; i++) {
            ExpandItem item = new ExpandItem(expandBar, SWT.NONE);
            item.setText("Expand " + i);
            Composite content = new Composite(expandBar, SWT.NONE);
            content.setLayout(new RowLayout());
            Button inner = new Button(content, SWT.PUSH);
            inner.setText("Inside " + i);
            content.pack();
            item.setControl(content);
            item.setHeight(content.computeSize(SWT.DEFAULT, SWT.DEFAULT).y);
            item.setExpanded(i == 0);
        }

        // CoolBar
        Group coolGroup = section(root, "CoolBar");
        coolGroup.setLayout(new FillLayout());
        CoolBar coolBar = new CoolBar(coolGroup, SWT.FLAT | SWT.BORDER);
        for (String toolLabel : new String[] {"New", "Open", "Save"}) {
            CoolItem item = new CoolItem(coolBar, SWT.NONE);
            Button b = new Button(coolBar, SWT.PUSH);
            b.setText(toolLabel);
            b.addSelectionListener(widgetSelectedAdapter(e -> status.setText(toolLabel + " cool button clicked")));
            Point size = b.computeSize(SWT.DEFAULT, SWT.DEFAULT);
            item.setControl(b);
            item.setPreferredSize(item.computeSize(size.x, size.y));
        }

        // Slider / Scale / Spinner — the value controls. Each posts its current value to the
        // status Label so the suite can assert the Java round-trip, and each carries live
        // `selection` state to assert directly.
        Group valueGroup = section(root, "Slider / Scale / Spinner");
        valueGroup.setLayout(new GridLayout(1, false));
        Slider slider = new Slider(valueGroup, SWT.HORIZONTAL);
        slider.setMinimum(0);
        slider.setMaximum(100);
        slider.setSelection(25);
        slider.setLayoutData(fillH);
        slider.addSelectionListener(widgetSelectedAdapter(e -> status.setText("Slider at " + slider.getSelection())));
        Scale scale = new Scale(valueGroup, SWT.HORIZONTAL);
        scale.setMinimum(0);
        scale.setMaximum(100);
        scale.setSelection(25);
        scale.setLayoutData(fillH);
        scale.addSelectionListener(widgetSelectedAdapter(e -> status.setText("Scale at " + scale.getSelection())));
        Spinner spinner = new Spinner(valueGroup, SWT.BORDER);
        spinner.setMinimum(0);
        spinner.setMaximum(100);
        spinner.setSelection(25);
        spinner.addSelectionListener(widgetSelectedAdapter(e -> status.setText("Spinner at " + spinner.getSelection())));
        // Starts at its maximum, so its up arrow wraps to the minimum.
        Spinner wrapSpinner = new Spinner(valueGroup, SWT.BORDER | SWT.WRAP);
        wrapSpinner.setMinimum(0);
        wrapSpinner.setMaximum(10);
        wrapSpinner.setSelection(10);
        wrapSpinner.addSelectionListener(widgetSelectedAdapter(e -> status.setText("Wrap Spinner at " + wrapSpinner.getSelection())));

        // ProgressBar / DateTime — the ProgressBar is display-only, so a Button advances it from
        // the Java side and the suite asserts the state render; the DateTime starts on a fixed
        // date so its state is deterministic.
        Group progressGroup = section(root, "ProgressBar / DateTime");
        progressGroup.setLayout(new GridLayout(2, false));
        ProgressBar progressBar = new ProgressBar(progressGroup, SWT.HORIZONTAL);
        progressBar.setMinimum(0);
        progressBar.setMaximum(100);
        progressBar.setSelection(30);
        progressBar.setLayoutData(fillH);
        Button advanceProgress = new Button(progressGroup, SWT.PUSH);
        advanceProgress.setText("Advance Progress");
        advanceProgress.addSelectionListener(widgetSelectedAdapter(e -> {
            progressBar.setSelection(progressBar.getSelection() + 10);
            status.setText("Progress at " + progressBar.getSelection());
        }));
        DateTime date = new DateTime(progressGroup, SWT.DATE | SWT.BORDER);
        date.setDate(2026, 6, 15); // months are 0-based: July 15, 2026
        date.addSelectionListener(widgetSelectedAdapter(e -> status.setText("Date changed")));
        DateTime dropDownDate = new DateTime(progressGroup, SWT.DATE | SWT.MEDIUM | SWT.DROP_DOWN | SWT.BORDER);
        dropDownDate.setDate(2026, 6, 15);

        // Menu / CLabel / Canvas — the CLabel carries the popup menu (each item posts to the
        // status Label) and the Canvas reports its mouse events the same way. The Canvas gets
        // NO menu: attaching one swallowed its mouse events (documented product gap).
        Group menuGroup = section(root, "Menu / CLabel / Canvas");
        menuGroup.setLayout(new RowLayout(SWT.HORIZONTAL));
        CLabel clabel = new CLabel(menuGroup, SWT.NONE);
        clabel.setText("Right-click me");
        clabel.setImage(new Image(display, getImagePath("synced.png"))); // image variant
        Menu popup = new Menu(clabel);
        for (String action : new String[] {"Menu Action", "Other Action"}) {
            MenuItem mi = new MenuItem(popup, SWT.PUSH);
            mi.setText(action);
            mi.addSelectionListener(widgetSelectedAdapter(e -> {
                // Web gap: an item click doesn't close/sync the menu (its modal barrier then
                // swallows every later click) — close it from Java, BEFORE the status update so
                // the status change guarantees the close was already delivered.
                popup.setVisible(false);
                status.setText(action + " clicked");
            }));
        }
        clabel.setMenu(popup);
        // Programmatic opener for manual exploration.
        Button openMenu = new Button(menuGroup, SWT.PUSH);
        openMenu.setText("Open Menu");
        openMenu.addSelectionListener(widgetSelectedAdapter(e -> popup.setVisible(true)));
        // A Menu built by the MenuDetect listener on every right-click, as the SWT ControlExample
        // does: the control has no Menu until the first one, and each replaces the last.
        Label detectLabel = new Label(menuGroup, SWT.BORDER);
        detectLabel.setText("Menu on detect");
        int[] detectMenus = {0};
        detectLabel.addListener(SWT.MenuDetect, e -> {
            Menu old = detectLabel.getMenu();
            if (old != null) old.dispose();
            Menu menu = new Menu(detectLabel);
            String action = "Detected Action " + ++detectMenus[0];
            MenuItem mi = new MenuItem(menu, SWT.PUSH);
            mi.setText(action);
            mi.addSelectionListener(widgetSelectedAdapter(s -> status.setText(action + " clicked")));
            detectLabel.setMenu(menu);
        });
        Canvas canvas = new Canvas(menuGroup, SWT.BORDER);
        canvas.setLayoutData(new org.eclipse.swt.layout.RowData(120, 60));
        canvas.addPaintListener(e -> {
            e.gc.setBackground(e.display.getSystemColor(SWT.COLOR_DARK_CYAN));
            e.gc.fillRectangle(10, 10, 100, 40);
        });
        // Counted, like the link's clicks.
        int[] canvasClicks = {0};
        canvas.addMouseListener(new MouseAdapter() {
            @Override
            public void mouseDown(MouseEvent e) {
                status.setText("Canvas clicked (" + ++canvasClicks[0] + ")");
            }
        });
        // A hidden Canvas hosting a Text (a custom combo's shape): neither may paint. Not excluded
        // from the RowLayout, so both keep real bounds while hidden.
        Canvas hiddenCanvas = new Canvas(menuGroup, SWT.BORDER);
        hiddenCanvas.setLayout(new FillLayout());
        new Text(hiddenCanvas, SWT.READ_ONLY).setText(HIDDEN_CANVAS_CHILD_TEXT);
        hiddenCanvas.setLayoutData(new org.eclipse.swt.layout.RowData(120, 24));
        hiddenCanvas.setVisible(false);

        // SashForm / Sash — the SashForm holds two panes (its internal sash resizes them); the
        // standalone Sash reports its drag to Java, which is the observable event.
        Group sashGroup = section(root, "SashForm / Sash");
        sashGroup.setLayout(new GridLayout(1, false));
        SashForm sashForm = new SashForm(sashGroup, SWT.HORIZONTAL);
        GridData sashFormData = new GridData(SWT.FILL, SWT.CENTER, true, false);
        sashFormData.heightHint = 50;
        sashForm.setLayoutData(sashFormData);
        Text leftPane = new Text(sashForm, SWT.BORDER | SWT.MULTI);
        leftPane.setText("Left pane");
        Text rightPane = new Text(sashForm, SWT.BORDER | SWT.MULTI);
        rightPane.setText("Right pane");
        sashForm.setWeights(new int[] {1, 1});
        Sash sash = new Sash(sashGroup, SWT.VERTICAL);
        GridData sashData = new GridData(SWT.CENTER, SWT.CENTER, false, false);
        sashData.widthHint = 8;
        sashData.heightHint = 30;
        sash.setLayoutData(sashData);
        // Count Sash Selection events on a dedicated Label (the shared status is clobbered by the
        // Browser's async title listener) so a scenario can assert they fire during the drag.
        Label sashEventsLabel = new Label(sashGroup, SWT.NONE);
        sashEventsLabel.setText("Sash events: 0");
        int[] sashDragEvents = {0};
        sash.addSelectionListener(widgetSelectedAdapter(e -> {
            sashDragEvents[0]++;
            sashEventsLabel.setText("Sash events: " + sashDragEvents[0]);
            status.setText("Sash dragged (" + sashDragEvents[0] + ")");
        }));

        // ToolTip / ScrolledComposite — the balloon ToolTip is shown programmatically (its
        // observable state is VToolTip.visible/text); the ScrolledComposite hosts content taller
        // than its viewport.
        Group tipGroup = section(root, "ToolTip / ScrolledComposite");
        tipGroup.setLayout(new GridLayout(2, false));
        ToolTip tip = new ToolTip(shell, SWT.BALLOON | SWT.ICON_INFORMATION);
        tip.setText("Gallery tip");
        tip.setMessage("This balloon came from Java");
        Button showTip = new Button(tipGroup, SWT.PUSH);
        showTip.setText("Show Tooltip");
        showTip.addSelectionListener(widgetSelectedAdapter(e -> tip.setVisible(true)));
        ScrolledComposite scrolled = new ScrolledComposite(tipGroup, SWT.V_SCROLL | SWT.BORDER);
        GridData scrolledData = new GridData(SWT.FILL, SWT.CENTER, true, false);
        scrolledData.heightHint = 60;
        scrolled.setLayoutData(scrolledData);
        Composite scrolledContent = new Composite(scrolled, SWT.NONE);
        scrolledContent.setLayout(new GridLayout(1, false));
        Text scrolledTop = new Text(scrolledContent, SWT.READ_ONLY);
        scrolledTop.setText("Scrolled content top");
        for (int i = 1; i <= 5; i++) {
            Label filler = new Label(scrolledContent, SWT.NONE);
            filler.setText("Scrolled row " + i);
        }
        scrolledContent.pack();
        scrolled.setContent(scrolledContent);
        scrolled.setMinSize(scrolledContent.computeSize(SWT.DEFAULT, SWT.DEFAULT));
        scrolled.setExpandHorizontal(true);
        scrolled.setExpandVertical(false);

        // Browser — an embedded webview (iframe on web) with inline HTML. The TitleListener is
        // the Java-observable signal: "Reload Browser" re-sets the same content, whose load
        // fires a TitleChanged round trip (Java -> iframe -> Java).
        Group browserGroup = section(root, "Browser");
        browserGroup.setLayout(new GridLayout(1, false));
        Browser browser = new Browser(browserGroup, SWT.NONE);
        GridData browserData = new GridData(SWT.FILL, SWT.CENTER, true, false);
        browserData.heightHint = 60;
        browser.setLayoutData(browserData);
        String browserHtml = "<html><head><title>Gallery Browser</title></head>"
                + "<body><h1>Hello from Browser <a href='http://gallery.invalid/next'>Next page</a></h1>"
                + "</body></html>";
        browser.setText(browserHtml);
        // Only report scenario-driven titles: the initial load and the reset's restore both
        // carry the original title, and their async echo would otherwise overwrite whatever
        // status the next scenario just wrote (same family as the StyledText reset guard).
        // "swtflutter" is also filtered: it's web/index.html's OUTER page <title>, not real
        // iframe content — a product bug where Browser's web TitleListener
        // occasionally reports the top-level page's title instead of the embedded content's,
        // repeatedly clobbering the shared status label for whatever scenario is running (the
        // same class of interference Sash's dedicated "Sash events:" Label was built to dodge,
        // see above). Filtering the known-bad value here protects every status-based
        // scenario in the suite until the underlying frame-scoping bug is fixed.
        browser.addTitleListener(e -> {
            // The local page reports its location instead.
            if (!"Gallery Browser".equals(e.title) && !"swtflutter".equals(e.title)
                    && !"Gallery Local Page".equals(e.title)) {
                status.setText("Browser title: " + e.title);
            }
        });
        boolean[] browserReloaded = {false};
        // The link names a page this listener shows itself, the way an intro page's links do.
        browser.addLocationListener(LocationListener.changingAdapter(e -> {
            if (e.location == null || !e.location.startsWith("http://gallery.invalid/")) return;
            e.doit = false;
            browserReloaded[0] = true;
            browser.setText("<html><head><title>Gallery Browser Link</title></head>"
                    + "<body><h1>Link handled</h1></body></html>");
        }));

        // Dialog — a secondary (child) Shell with its own Text input, opened modally on
        // demand. Unlike MessageBox (a one-off Flutter showDialog()), this exercises a real
        // DartShell: it renders as a Positioned overlay inside the same Display Stack (see
        // display_evolve.dart), not a separate browser tab/window.
        Group dialogGroup = section(root, "Dialog");
        dialogGroup.setLayout(new RowLayout(SWT.HORIZONTAL));
        Button openDialog = new Button(dialogGroup, SWT.PUSH);
        openDialog.setText("Open Dialog");
        // Lives here, NOT in the Browser section: any sibling of the embedded webview (a
        // platform view) loses its DOM semantics node — renders fine, but locators never
        // resolve it (documented product gap). Loads content with a DIFFERENT title: reloading
        // identical content fires no TitleChanged (and same-content navigations dedup).
        Button reloadBrowser = new Button(dialogGroup, SWT.PUSH);
        reloadBrowser.setText("Reload Browser");
        reloadBrowser.addSelectionListener(widgetSelectedAdapter(e -> {
            browserReloaded[0] = true;
            browser.setText("<html><head><title>Gallery Browser Reloaded</title></head>"
                    + "<body><h1>Hello again</h1></body></html>");
        }));
        // A page whose <base href> and stylesheet are local files, the way an Eclipse intro page
        // is. It is still a setText document, so its location reads about:blank.
        boolean[] localPageShown = {false};
        browser.addLocationListener(LocationListener.changedAdapter(e -> {
            if (localPageShown[0]) status.setText("Local page location: " + e.location);
        }));
        Button showLocalPage = new Button(dialogGroup, SWT.PUSH);
        showLocalPage.setText("Show Local Page");
        String[] localPageBase = {null};
        showLocalPage.addSelectionListener(widgetSelectedAdapter(e -> {
            if (localPageBase[0] == null) {
                try {
                    Path dir = Files.createTempDirectory("gallery-local-page");
                    Path css = Files.write(dir.resolve("local.css"), "h1 { color: green; }".getBytes());
                    dir.toFile().deleteOnExit();
                    css.toFile().deleteOnExit();
                    localPageBase[0] = dir.toUri().toString();
                } catch (IOException ex) {
                    status.setText("Local page: " + ex);
                    return;
                }
            }
            String base = localPageBase[0];
            browserReloaded[0] = true;
            localPageShown[0] = true;
            browser.setText("<html><head><base href='" + base + "'>"
                    + "<link rel='stylesheet' href='" + base + "local.css'>"
                    + "<title>Gallery Local Page</title></head>"
                    + "<body><h1>Local page</h1></body></html>");
        }));
        openDialog.addSelectionListener(widgetSelectedAdapter(e -> {
            Shell dialog = new Shell(shell, SWT.DIALOG_TRIM | SWT.APPLICATION_MODAL);
            dialog.setText("Enter your name");
            dialog.setLayout(new GridLayout(1, false));

            Label prompt = new Label(dialog, SWT.NONE);
            prompt.setText("Your name:");

            // A text Label, an empty one and their row sharing one GridData, as
            // FilteredItemsSelectionDialog's "Matching items:" row does.
            Composite matchingRow = new Composite(dialog, SWT.NONE);
            GridLayout matchingLayout = new GridLayout(2, false);
            matchingLayout.marginWidth = 0;
            matchingLayout.marginHeight = 0;
            matchingRow.setLayout(matchingLayout);
            GridData matchingData = new GridData(GridData.FILL_HORIZONTAL);
            Label matchingLabel = new Label(matchingRow, SWT.NONE);
            matchingLabel.setText("Matching items:");
            matchingLabel.setLayoutData(matchingData);
            new Label(matchingRow, SWT.RIGHT).setLayoutData(matchingData);
            matchingRow.setLayoutData(matchingData);

            Text nameInput = new Text(dialog, SWT.BORDER);
            GridData inputData = new GridData(SWT.FILL, SWT.CENTER, true, false);
            inputData.widthHint = 220;
            nameInput.setLayoutData(inputData);

            Button ok = new Button(dialog, SWT.PUSH);
            ok.setText("OK");
            ok.setLayoutData(new GridData(SWT.RIGHT, SWT.CENTER, false, false));
            ok.addSelectionListener(widgetSelectedAdapter(okEvent -> {
                System.out.println("Dialog input: " + nameInput.getText());
                dialog.dispose();
            }));

            // Escape closes the dialog, like a real dialog/palette. The listener sits on the
            // focused input (not the Shell) — the same wiring as a real-world command-palette-style
            // dialog: it verifies an Escape caught at the Shell's focus scope is walked to the focus
            // control's Traverse listener.
            nameInput.addListener(SWT.Traverse, traverseEvent -> {
                if (traverseEvent.detail == SWT.TRAVERSE_ESCAPE) {
                    dialog.dispose();
                }
            });

            dialog.pack();
            // Center it on the main shell instead of leaving it wherever SWT's default
            // placement lands — at the gallery's size, the default position can overlap
            // visually with whatever section happens to be underneath it.
            org.eclipse.swt.graphics.Rectangle parentBounds = shell.getBounds();
            org.eclipse.swt.graphics.Point dialogSize = dialog.getSize();
            dialog.setLocation(
                parentBounds.x + (parentBounds.width - dialogSize.x) / 2,
                parentBounds.y + (parentBounds.height - dialogSize.y) / 2);
            dialog.open();
            // Focus the input so it becomes the display's focus control (tracked by DisplayBridge):
            // that is what an Escape caught at the Shell's focus scope resolves to when walking the
            // Traverse up to the listener above.
            nameInput.setFocus();
        }));

        // Reset affordance for the E2E suite: one live Display serves every scenario (Scope.SUITE),
        // so between tests the widgets are restored to baseline in place — no JVM/server restart.
        // The status Label is set back to baseline *last*: WebSocket delivery and Flutter processing
        // both preserve order, so once the suite sees the status at baseline every earlier restore
        // has already been applied — that's the signal it waits on (see GalleryInstance.reset).
        Button resetGallery = new Button(resetRow, SWT.PUSH);
        resetGallery.setText("Reset Gallery");
        resetGallery.setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));
        // A snippet named here and confirmed with Enter takes the place of the sections until the
        // reset, for scenarios that need a screen the gallery does not have.
        Text snippetField = new Text(resetRow, SWT.BORDER | SWT.SINGLE);
        snippetField.setMessage("Snippet");
        GridData snippetFieldData = new GridData(SWT.END, SWT.CENTER, false, false);
        snippetFieldData.widthHint = 200;
        snippetField.setLayoutData(snippetFieldData);
        GallerySnippetHost snippets = new GallerySnippetHost(shell, resetGallery);
        snippetField.addSelectionListener(widgetDefaultSelectedAdapter(e -> {
            String name = snippetField.getText().trim();
            if (snippets.show(name)) {
                snippetField.setText("");
            } else {
                status.setText("No snippet named " + name);
            }
        }));
        resetGallery.addSelectionListener(widgetSelectedAdapter(e -> {
            snippets.close();
            if (!snippetField.getText().isEmpty()) {
                snippetField.setText("");
            }
            for (Shell child : shell.getShells()) {
                child.dispose();
            }
            check.setSelection(false);
            radioA.setSelection(false);
            radioB.setSelection(false);
            toggle.setSelection(false);
            toolCheck.setSelection(false);
            toolRadio.setSelection(false);
            combo.select(0);
            // Only when a scenario changed it: setText fires the ModifyListener above, and its
            // web round-trip echo can land after the baseline status below and clobber the next
            // scenario.
            if (!EDITABLE_COMBO_BASELINE.equals(editableCombo.getText())) {
                editableCombo.setText(EDITABLE_COMBO_BASELINE);
            }
            ccombo.select(0);
            list.deselectAll();
            text.setText("Editable text field");
            // Same echo concern as the editable Combo above.
            if (!NO_WRAP_TEXT.equals(noWrapText.getText())) {
                noWrapText.setText(NO_WRAP_TEXT);
            }
            // Only touch the StyledText when a scenario actually changed it: setText fires its
            // ModifyListener, whose web round-trip echo can land AFTER the baseline status below
            // and overwrite the next scenario's status assert with "StyledText modified".
            String styledBaseline = "Multi-line\nstyled text\nwith several lines.";
            if (!styledBaseline.equals(styledText.getText())) {
                styledText.setText(styledBaseline);
            }
            // Same echo concern as the StyledText above.
            if (!identifierText.getText().isEmpty()) {
                identifierText.setText("");
            }
            table.deselectAll();
            // A scenario may leave the cell editor open, its ticks toggled and its columns
            // reordered; that is this section's whole observable state.
            if (cellEditor[0] != null && !cellEditor[0].isDisposed()) cellEditor[0].dispose();
            for (int i = 0; i < OWNER_DRAW_BASELINE.length; i++) {
                ownerDrawTicks[i] = false;
                ownerDrawTable.getItem(i).setText(1, OWNER_DRAW_BASELINE[i]);
            }
            ownerDrawTable.setColumnOrder(new int[] {0, 1, 2});
            ownerDrawTable.deselectAll();
            ownerDrawTable.redraw();
            tree.deselectAll();
            for (TreeItem branch : tree.getItems()) {
                branch.setExpanded(false);
            }
            tree.getItem(0).setExpanded(true);
            tree.setTopItem(tree.getItem(0));
            restoreCTabs.run();
            ctab.setSelection(0);
            tabFolder.setSelection(0);
            ExpandItem[] barItems = expandBar.getItems();
            for (int i = 0; i < barItems.length; i++) {
                barItems[i].setExpanded(i == 0);
            }
            slider.setSelection(25);
            scale.setSelection(25);
            spinner.setSelection(25);
            wrapSpinner.setSelection(10);
            progressBar.setSelection(30);
            date.setDate(2026, 6, 15);
            dropDownDate.setDate(2026, 6, 15);
            popup.setVisible(false); // a failed scenario may leave the context menu up
            tip.setVisible(false);
            if (browserReloaded[0]) { // restore silently (the TitleListener ignores the original title)
                browserReloaded[0] = false;
                localPageShown[0] = false;
                browser.setText(browserHtml);
            }
            sashForm.setWeights(new int[] {1, 1});
            sashDragEvents[0] = 0;
            sashEventsLabel.setText("Sash events: 0");
            linkClicks[0] = 0;
            canvasClicks[0] = 0;
            Menu detectMenu = detectLabel.getMenu(); // a failed scenario may leave it up
            detectLabel.setMenu(null);
            if (detectMenu != null) detectMenu.dispose();
            detectMenus[0] = 0;
            status.setText("Status: (no interaction yet)");
        }));

        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) {
                display.sleep();
            }
        }
        display.dispose();
    }

    // Without an explicit widthHint, GridLayout sizes each column to its content's natural
    // (uncompressed) preferred width — with 2 equal columns that easily exceeds a normal
    // browser window. Capping every section to the same width keeps the whole gallery inside
    // ~1000px regardless of how wide any one widget's content wants to be.
    private static final int SECTION_WIDTH = 460;
    private static final int CLOSABLE_TAB_INDEX = 2;

    /** The line breaks of {@code text} in order, each spelled as its escape ({@code \r}, {@code \n}). */
    private static String lineBreaksOf(String text) {
        return text.replaceAll("[^\r\n]", "").replace("\r", "\\r").replace("\n", "\\n");
    }

    /** Empty until it is shown, as a JFace MenuManager that fills its Menu on SWT.Show. */
    private static Menu treeContextMenu(Tree tree, Label status) {
        Menu menu = new Menu(tree);
        menu.addListener(SWT.Show, e -> {
            for (MenuItem item : menu.getItems()) item.dispose();
            MenuItem open = new MenuItem(menu, SWT.PUSH);
            open.setText("Open Branch");
            open.addSelectionListener(widgetSelectedAdapter(s -> status.setText("Tree menu: Open Branch")));
        });
        return menu;
    }

    /**
     * Names the tree's selection in {@code status}; one a click delivers after its release, too late for an
     * application that reads the selection on MouseUp, says so.
     */
    private static void reportTreeSelection(Tree tree, Label status) {
        boolean[] selectedThisPress = {false};
        boolean[] releasedUnselected = {false};
        tree.addListener(SWT.MouseDown, e -> {
            selectedThisPress[0] = false;
            releasedUnselected[0] = false;
        });
        tree.addListener(SWT.MouseUp, e -> releasedUnselected[0] = !selectedThisPress[0]);
        tree.addListener(SWT.KeyDown, e -> releasedUnselected[0] = false);
        tree.addSelectionListener(widgetSelectedAdapter(e -> {
            String prefix = releasedUnselected[0] ? "Tree item selected after its release: " : "Tree item selected: ";
            selectedThisPress[0] = true;
            releasedUnselected[0] = false;
            status.setText(prefix + tree.getSelection()[0].getText());
        }));
    }

    private static Group section(Composite parent, String title) {
        Group group = new Group(parent, SWT.NONE);
        group.setText(title);
        GridData data = new GridData(SWT.FILL, SWT.CENTER, false, false);
        data.widthHint = SECTION_WIDTH;
        group.setLayoutData(data);
        return group;
    }

    /** Resolves a bundled resource (e.g. `close.png`) to an on-disk path, extracting it to a
     * temp file when the resource lives inside a jar. */
    private static String getImagePath(String imageName) throws IOException {
        URL resourceUrl = GallerySnippet.class.getResource("/" + imageName);
        if (resourceUrl == null) {
            throw new IllegalArgumentException("Resource not found: " + imageName);
        }
        if ("file".equals(resourceUrl.getProtocol())) {
            // Via toURI(), not getPath(): on Windows getPath() yields a leading-slash, still
            // URL-encoded form ("/C:/dir%20name/x.png") that Paths.get rejects.
            try {
                return Paths.get(resourceUrl.toURI()).toString();
            } catch (URISyntaxException e) {
                throw new IOException("Cannot resolve resource: " + imageName, e);
            }
        } else {
            InputStream is = GallerySnippet.class.getResourceAsStream("/" + imageName);
            Path tmpDir = Files.createTempDirectory("swt-evolve-images-");
            Path tmpFile = tmpDir.resolve(imageName);
            assert is != null;
            Files.copy(is, tmpFile, StandardCopyOption.REPLACE_EXISTING);
            tmpFile.toFile().deleteOnExit();
            return tmpFile.toAbsolutePath().toString();
        }
    }
}
