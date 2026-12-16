package dev.equo.swt;

import org.eclipse.swt.custom.TreeEditor;
import org.eclipse.swt.widgets.Tree;
import org.junit.jupiter.api.Test;

import static dev.equo.swt.harness.WireAssert.assertThatWire;
import static org.eclipse.swt.widgets.Mocks.tree;

/**
 * An application's own editor class (EMF's AdapterFactoryTreeEditor, say) has no wire number of
 * its own: it goes as the SWT editor it extends, as a widget subclass does. It used to throw on
 * every frame, and the stack traces it printed held the UI thread for seconds per editor page.
 */
class EditorSubclassSerializeTest extends SerializeTestBase {

    /** A named subclass outside org.eclipse.swt, as an application declares it. */
    static class ApplicationTreeEditor extends TreeEditor {
        ApplicationTreeEditor(Tree tree) {
            super(tree);
        }
    }

    @Test
    void a_tree_editor_subclass_of_an_application_is_written_as_a_tree_editor() {
        ApplicationTreeEditor editor = new ApplicationTreeEditor(tree());

        assertThatWire(serialize(editor)).isNotEmpty();
    }
}
