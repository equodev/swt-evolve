package org.eclipse.swt.custom;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import dev.equo.swt.size.CTabFolderSizes;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.PaletteData;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Layout;
import org.eclipse.swt.widgets.Mocks;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * A folder prefers the size that fits any of its pages, not only the one showing: a dialog that
 * resizes itself to its preferred size does it before the user visits the other tabs.
 */
@ExtendWith(Mocks.class)
class CTabFolderPreferredSizeTest {

    /** A page of a fixed size; a width hint narrower than the page doubles its height, as wrapping would. */
    static class PageLayout extends Layout {
        private final int width;
        private final int height;

        PageLayout(int width, int height) {
            this.width = width;
            this.height = height;
        }

        @Override
        protected Point computeSize(Composite composite, int wHint, int hHint, boolean changed) {
            return new Point(width, wHint != SWT.DEFAULT && wHint < width ? 2 * height : height);
        }

        @Override
        protected void layout(Composite composite, boolean changed) {
        }
    }

    private Shell shell;
    private CTabFolder folder;

    @BeforeAll
    static void useEquo() {
        Config.forceEquo();
    }

    @AfterAll
    static void reset() {
        Config.defaultToEclipse();
    }

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        shell = Mocks.shell();
        folder = new CTabFolder(shell, SWT.NONE);
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    private Composite page(int width, int height) {
        Composite page = new Composite(folder, SWT.NONE);
        page.setLayout(new PageLayout(width, height));
        CTabItem item = new CTabItem(folder, SWT.NONE);
        item.setText("Page");
        item.setControl(page);
        return page;
    }

    private Point preferred() {
        return folder.computeSize(SWT.DEFAULT, SWT.DEFAULT);
    }

    private Point trimmed(int width, int height) {
        Rectangle trim = folder.computeTrim(0, 0, width, height);
        return new Point(trim.width, trim.height);
    }

    @Test
    void aWiderPageThatIsNotSelectedCounts() {
        page(500, 300);
        page(900, 200);
        folder.setSelection(0);

        assertThat(preferred().x).isEqualTo(trimmed(900, 300).x);
    }

    @Test
    void aTallerPageThatIsNotSelectedCounts() {
        page(900, 200);
        page(500, 300);
        folder.setSelection(0);

        assertThat(preferred().y).isEqualTo(trimmed(900, 300).y);
    }

    @Test
    void aScrolledPageCountsWithItsContentsMinimumSize() {
        page(500, 300);
        ScrolledComposite scrolled = new ScrolledComposite(folder, SWT.H_SCROLL | SWT.V_SCROLL);
        Composite content = new Composite(scrolled, SWT.NONE);
        content.setLayout(new PageLayout(900, 200));
        scrolled.setContent(content);
        scrolled.setExpandHorizontal(true);
        scrolled.setExpandVertical(true);
        scrolled.setMinSize(content.computeSize(SWT.DEFAULT, SWT.DEFAULT));
        CTabItem item = new CTabItem(folder, SWT.NONE);
        item.setText("Scrolled");
        item.setControl(scrolled);
        folder.setSelection(0);

        assertThat(preferred().x).isGreaterThanOrEqualTo(900);
    }

    @Test
    void selectingAnotherTabLeavesThePreferredSizeAlone() {
        page(500, 300);
        page(900, 200);
        folder.setSelection(0);
        Point before = preferred();

        folder.setSelection(1);

        assertThat(preferred()).isEqualTo(before);
    }

    @Test
    void theStripAndTheFrameAreAddedOnce() {
        page(900, 300);
        folder.setSelection(0);

        assertThat(preferred()).isEqualTo(trimmed(900, 300));
    }

    @Test
    void theWidthHintReachesThePages() {
        page(900, 300);
        folder.setSelection(0);

        assertThat(folder.computeSize(400, SWT.DEFAULT)).isEqualTo(trimmed(400, 600));
    }

    @Test
    void aFolderPackedOnANarrowTabFitsTheWideOne() {
        page(500, 300);
        page(900, 200);
        folder.setSelection(0);
        folder.pack();

        folder.setSelection(1);

        Rectangle client = folder.getClientArea();
        assertThat(new Point(client.width, client.height)).isEqualTo(new Point(900, 300));
    }

    @Test
    void aFolderWithNoPageHasADefaultHeight() {
        new CTabItem(folder, SWT.NONE).setText("Tab");

        assertThat(preferred().y).isEqualTo(trimmed(0, DartCTabFolder.DEFAULT_HEIGHT).y);
    }

    @Test
    void aMinimizedFolderLeavesItsPagesOut() {
        page(900, 300);
        folder.setSelection(0);
        folder.setMinimized(true);

        assertThat(preferred().y).isEqualTo(trimmed(0, DartCTabFolder.DEFAULT_HEIGHT).y);
    }

    private CTabItem tab(CTabFolder parent, String text) {
        CTabItem item = new CTabItem(parent, SWT.NONE);
        item.setText(text);
        return item;
    }

    private static int tabWidth(CTabFolder parent, int index, int state) {
        return parent.getRenderer().computeSize(index, state, null, SWT.DEFAULT, SWT.DEFAULT).x;
    }

    @Test
    void longTabsWiderThanThePagesAllFit() {
        page(110, 60);
        folder.getItem(0).setText("Common Configuration Settings");
        tab(folder, "Environment Variables");
        folder.setSelection(0);

        int strip = tabWidth(folder, 0, SWT.SELECTED) + tabWidth(folder, 1, SWT.NONE);

        assertThat(strip).isGreaterThan(160);
        assertThat(preferred().x).isEqualTo(trimmed(strip, 60).x);
    }

    @Test
    void aSingleFolderFitsItsWidestTabOnly() {
        CTabFolder single = new CTabFolder(shell, SWT.SINGLE);
        for (String text : new String[]{"a", "b", "c", "A longer tab", "e", "f"}) tab(single, text);
        ((DartCTabFolder) single.getImpl()).setChevronVisible(false);
        single.setSelection(0);

        int widest = tabWidth(single, 3, SWT.SELECTED);

        assertThat(single.computeSize(SWT.DEFAULT, SWT.DEFAULT).x)
                .isEqualTo(single.computeTrim(0, 0, widest, 0).width);
    }

    @Test
    void theImageAndTheDrawnCloseButtonOfEachTabCount() {
        int label = tabWidth(folder, folder.indexOf(tab(folder, "A tab with some text")), SWT.NONE);
        folder.getItem(0).dispose();
        Image image = new Image(shell.getDisplay(), new ImageData(16, 16, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF)));
        for (int i = 0; i < 2; i++) {
            CTabItem item = new CTabItem(folder, SWT.CLOSE);
            item.setText("A tab with some text");
            item.setImage(image);
        }
        folder.setUnselectedCloseVisible(false);
        folder.setSelection(0);

        int strip = 2 * (label + CTabFolderSizes.TAB_IMAGE_EXTRA) + CTabFolderSizes.TAB_CLOSE_EXTRA;

        assertThat(preferred().x).isEqualTo(trimmed(strip, 0).x);
    }

    @ParameterizedTest
    @ValueSource(ints = {SWT.RIGHT, SWT.FILL, SWT.RIGHT | SWT.WRAP})
    void theTopRightControlHasRoomBesideTheTabs(int alignment) {
        page(110, 60);
        folder.setSelection(0);
        Composite right = new Composite(folder, SWT.NONE);
        right.setLayout(new PageLayout(210, 10));
        folder.setTopRight(right, alignment);

        int strip = tabWidth(folder, 0, SWT.SELECTED) + 210 + 2 * DartCTabFolder.SPACING;

        assertThat(preferred().x).isEqualTo(trimmed(strip, 60).x);
    }

    @Test
    void aHiddenTopRightControlTakesNoRoom() {
        page(110, 60);
        folder.setSelection(0);
        Point before = preferred();
        Composite right = new Composite(folder, SWT.NONE);
        right.setLayout(new PageLayout(210, 10));
        folder.setTopRight(right);

        right.setVisible(false);

        assertThat(preferred()).isEqualTo(before);
    }
}
