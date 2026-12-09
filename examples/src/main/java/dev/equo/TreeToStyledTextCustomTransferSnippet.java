package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.StyledText;
import org.eclipse.swt.dnd.ByteArrayTransfer;
import org.eclipse.swt.dnd.DND;
import org.eclipse.swt.dnd.DragSource;
import org.eclipse.swt.dnd.DragSourceAdapter;
import org.eclipse.swt.dnd.DragSourceEvent;
import org.eclipse.swt.dnd.DropTarget;
import org.eclipse.swt.dnd.DropTargetAdapter;
import org.eclipse.swt.dnd.DropTargetEvent;
import org.eclipse.swt.dnd.TextTransfer;
import org.eclipse.swt.dnd.Transfer;
import org.eclipse.swt.dnd.TransferData;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Tree;
import org.eclipse.swt.widgets.TreeItem;

import java.nio.charset.StandardCharsets;

/**
 * Drags a tree item, offered only as a custom ByteArrayTransfer, or a label, offered as text too,
 * onto a StyledText whose existing DropTarget gains that transfer later through setTransfer, as an
 * editor that accepts code snippets does. A drop inserts the snippet at the caret. Prints each DnD
 * event.
 */
public class TreeToStyledTextCustomTransferSnippet {

    static class SnippetTransfer extends ByteArrayTransfer {
        static final SnippetTransfer INSTANCE = new SnippetTransfer();
        private static final String NAME = "snippet-transfer";
        private static final int ID = registerType(NAME);

        @Override
        protected int[] getTypeIds() {
            return new int[] {ID};
        }

        @Override
        protected String[] getTypeNames() {
            return new String[] {NAME};
        }

        @Override
        protected void javaToNative(Object object, TransferData transferData) {
            super.javaToNative(((String) object).getBytes(StandardCharsets.UTF_8), transferData);
        }

        @Override
        protected Object nativeToJava(TransferData transferData) {
            byte[] bytes = (byte[]) super.nativeToJava(transferData);
            return bytes == null ? null : new String(bytes, StandardCharsets.UTF_8);
        }
    }

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("TreeToStyledTextCustomTransferSnippet");
        shell.setLayout(new FillLayout());

        Tree tree = new Tree(shell, SWT.BORDER | SWT.SINGLE);
        TreeItem module = new TreeItem(tree, SWT.NONE);
        module.setText("I/O Port");
        TreeItem call = new TreeItem(module, SWT.NONE);
        call.setText("Call Open()");
        call.setData("err = Open(&ctrl, &cfg);\n");
        module.setExpanded(true);

        DragSource source = new DragSource(tree, DND.DROP_COPY);
        source.setTransfer(SnippetTransfer.INSTANCE);
        source.addDragListener(new DragSourceAdapter() {
            @Override
            public void dragStart(DragSourceEvent e) {
                TreeItem[] sel = tree.getSelection();
                e.doit = sel.length == 1 && sel[0].getData() != null;
                System.out.println("dragStart doit=" + e.doit);
            }

            @Override
            public void dragSetData(DragSourceEvent e) {
                e.data = tree.getSelection()[0].getData();
                System.out.println("dragSetData");
            }
        });

        Label chip = new Label(shell, SWT.BORDER);
        chip.setText("Call Close()");
        DragSource chipSource = new DragSource(chip, DND.DROP_COPY);
        chipSource.setTransfer(TextTransfer.getInstance(), SnippetTransfer.INSTANCE);
        chipSource.addDragListener(new DragSourceAdapter() {
            @Override
            public void dragSetData(DragSourceEvent e) {
                e.data = "err = Close(&ctrl);\n";
                System.out.println("chip dragSetData");
            }
        });

        StyledText editor = new StyledText(shell, SWT.BORDER | SWT.MULTI);
        editor.setText("void entry(void)\n{\n    /* add your own code here */\n}\n");
        DropTarget target = new DropTarget(editor, DND.DROP_COPY | DND.DROP_MOVE);
        target.setTransfer(TextTransfer.getInstance());

        DropTarget existing = (DropTarget) editor.getData(DND.DROP_TARGET_KEY);
        Transfer[] had = existing.getTransfer();
        Transfer[] grown = new Transfer[had.length + 1];
        System.arraycopy(had, 0, grown, 0, had.length);
        grown[had.length] = SnippetTransfer.INSTANCE;
        existing.setTransfer(grown);
        existing.addDropListener(new DropTargetAdapter() {
            @Override
            public void dragEnter(DropTargetEvent e) {
                System.out.println("dragEnter");
                e.detail = DND.DROP_COPY;
            }

            @Override
            public void drop(DropTargetEvent e) {
                System.out.println("drop data=" + e.data);
                if (e.data instanceof String) {
                    editor.insert((String) e.data);
                }
            }
        });

        shell.setSize(720, 320);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) {
                display.sleep();
            }
        }
        display.dispose();
    }
}
