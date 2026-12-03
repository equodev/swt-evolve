package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.TreeEditor;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.Rectangle;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Where a TreeEditor puts its control on a column-less tree, as an inline rename does: over the
 * item's label, past its indent and image, stretched to the client area's right edge. Flutter
 * draws the control at these bounds (tree_editor_bounds_test.dart).
 */
@ExtendWith(Mocks.class)
class TreeEditorBoundsTest {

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
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    @Test
    void aGrabbingLeftEditorStartsAfterTheNestedItemImage() {
        Tree tree = new Tree(Mocks.shell(), SWT.NONE);
        tree.setBounds(0, 0, 300, 200);
        Image image = new Image(tree.getDisplay(), 16, 16);
        try {
            TreeItem folder = new TreeItem(tree, SWT.NONE);
            folder.setText("docs");
            folder.setImage(image);
            TreeItem file = new TreeItem(folder, SWT.NONE);
            file.setText("x.txt");
            file.setImage(image);
            folder.setExpanded(true);

            TreeEditor editor = new TreeEditor(tree);
            editor.horizontalAlignment = SWT.LEFT;
            editor.grabHorizontal = true;
            Composite box = new Composite(tree, SWT.NONE);
            editor.setEditor(box, file);

            Rectangle bounds = box.getBounds();
            Rectangle image0 = file.getImageBounds(0);
            Rectangle area = tree.getClientArea();
            assertThat(image0.x).isGreaterThan(folder.getImageBounds(0).x);
            assertThat(bounds.x).isEqualTo(image0.x + image0.width);
            assertThat(bounds.y).isEqualTo(file.getBounds(0).y);
            assertThat(bounds.height).isEqualTo(file.getBounds(0).height);
            assertThat(bounds.x + bounds.width).isEqualTo(area.x + area.width);
        } finally {
            image.dispose();
        }
    }
}
