package org.eclipse.swt.widgets;

import dev.equo.swt.SerializeTestBase;
import dev.equo.swt.size.TableItemTheme;
import dev.equo.swt.size.TreeItemTheme;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Font;
import org.eclipse.swt.graphics.FontData;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.widgets.Mocks.shell;

/**
 * A Tree's or Table's rows are drawn in the theme's item font. An owner-drawn row (a JFace
 * StyledCellLabelProvider, as the Project Explorer uses) draws in the font its item answers, so that
 * font has to be the theme's too, or its text comes out smaller than every other row's.
 */
@Tag("native-unit")
class RowThemeFontNativeTest extends SerializeTestBase {

    private static FontData face(Font font) {
        return font.getFontData()[0];
    }

    @Test
    @DisplayName("a Tree with no font of its own answers the theme's item font")
    void treeDefault() {
        Tree tree = new Tree(shell(), SWT.NONE);
        TreeItem item = new TreeItem(tree, SWT.NONE);

        assertThat(face(tree.getFont()).getName()).isEqualTo(TreeItemTheme.get().textStyle().name());
        assertThat(face(item.getFont(0)).getName()).isEqualTo(TreeItemTheme.get().textStyle().name());
    }

    @Test
    @DisplayName("a Tree and a cell set to the system font answer the theme's item font, in its style")
    void systemFontSet() {
        Tree tree = new Tree(shell(), SWT.NONE);
        Font system = tree.getDisplay().getSystemFont();
        tree.setFont(system);
        TreeItem item = new TreeItem(tree, SWT.NONE);
        FontData bold = face(system);
        Font boldSystem = new Font(tree.getDisplay(), bold.getName(), bold.getHeight(), SWT.BOLD);
        item.setFont(0, boldSystem);

        assertThat(face(tree.getFont()).getName()).isEqualTo(TreeItemTheme.get().textStyle().name());
        assertThat(face(item.getFont(0)).getName()).isEqualTo(TreeItemTheme.get().textStyle().name());
        assertThat(face(item.getFont(0)).getStyle() & SWT.BOLD).isEqualTo(SWT.BOLD);
        boldSystem.dispose();
    }

    @Test
    @DisplayName("a font of another face is kept as the application set it")
    void otherFaceKept() {
        Table table = new Table(shell(), SWT.NONE);
        Font mono = new Font(table.getDisplay(), "Courier New", 12, SWT.NORMAL);
        table.setFont(mono);

        assertThat(table.getFont()).isSameAs(mono);
        assertThat(TableItemTheme.get().textStyle().name()).isNotEqualTo("Courier New");
        mono.dispose();
    }

    @Test
    @DisplayName("a font the application set and then disposed is answered as it was set")
    void disposedFontKept() {
        Tree tree = new Tree(shell(), SWT.NONE);
        FontData system = face(tree.getDisplay().getSystemFont());
        Font font = new Font(tree.getDisplay(), system.getName(), system.getHeight(), SWT.NORMAL);
        tree.setFont(font);
        font.dispose();

        assertThat(tree.getFont()).isSameAs(font);
    }

    @Test
    @DisplayName("a theme font the application disposed is created again")
    void disposedThemeFontRecreated() {
        Tree tree = new Tree(shell(), SWT.NONE);
        tree.getFont().dispose();

        Font again = tree.getFont();

        assertThat(again.isDisposed()).isFalse();
        assertThat(face(again).getName()).isEqualTo(TreeItemTheme.get().textStyle().name());
    }

    @Test
    @DisplayName("other controls keep the system font")
    void otherControls() {
        Label label = new Label(shell(), SWT.NONE);

        assertThat(face(label.getFont()).getName()).isEqualTo(face(label.getDisplay().getSystemFont()).getName());
    }
}
