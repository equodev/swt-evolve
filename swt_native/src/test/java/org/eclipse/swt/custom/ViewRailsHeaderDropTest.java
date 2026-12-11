package org.eclipse.swt.custom;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Mocks;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import java.lang.reflect.Constructor;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.custom.CTabFolderStripReports.reportsStrip;
import static org.mockito.Mockito.when;

/**
 * A view header the rails draw shows only its selected view's title, at the left. The workbench
 * docks a view dropped on a header only within the bounds of its showing tabs, so the selected tab
 * has to be laid out where its title is drawn, whatever tabs come before it.
 */
@ExtendWith(Mocks.class)
class ViewRailsHeaderDropTest {

    private static final int FOLDER_WIDTH = 723;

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
    @DisplayName("a view dropped on the title of a header whose selected view is not the first docks there")
    void dropOnTheTitleOfALaterSelectedView() throws Exception {
        CTabFolder folder = listedStack("Problems", "Target Platform State", "Sponsor the Eclipse IDE");
        folder.setSelection(2);
        DartCTabFolder impl = (DartCTabFolder) folder.getImpl();
        // As the render side reports a rails header: only the selected title, drawn at the left.
        reportsStrip(folder, "0,0,0,0,0,193;;0," + FOLDER_WIDTH + ";0,0,0;" + FOLDER_WIDTH + ";" + impl.stripLayoutSeq);

        assertThat(folder.getItem(2).getBounds().x).isZero();
        assertThat(ViewRails.insertionItem(folder, new Point(23, 14))).as("on the title's left half").isEqualTo(2);
        assertThat(ViewRails.insertionItem(folder, new Point(400, 14))).as("past the title").isEqualTo(3);
    }

    private static CTabFolder listedStack(String... labels) throws Exception {
        Shell shell = Mocks.shell();
        Display display = shell.getDisplay();
        when(display.getBounds()).thenReturn(new Rectangle(0, 0, 1920, 1080));
        CTabFolder folder = new CTabFolder(shell, SWT.BORDER | SWT.MULTI | SWT.FLAT);
        for (String label : labels) new CTabItem(folder, SWT.CLOSE).setText(label);
        folder.setBounds(0, 0, FOLDER_WIDTH, 178);

        Constructor<ViewRails> create = ViewRails.class.getDeclaredConstructor(Display.class);
        create.setAccessible(true);
        ViewRails rails = create.newInstance(display);
        rails.current = new ViewRails.Record(List.of(folder), List.of((long) ViewRails.LEFT_BOTTOM),
                List.of(), List.of(), List.of(), ViewRails.SMALL);
        when(display.getData(ViewRails.class.getName())).thenReturn(rails);
        when(display.getData("swt.evolve.viewRails")).thenReturn(Boolean.TRUE);
        return folder;
    }
}
