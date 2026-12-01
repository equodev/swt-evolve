package org.eclipse.swt.custom;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Event;
import org.eclipse.swt.widgets.Mocks;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.extension.ExtendWith;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * A close from the client names its tab by id. Both presses of a double-click on a tab's close
 * button reach the folder before the first close has run, carrying the same index; once the first
 * one disposes the tab, that index holds the next tab, which must stay open.
 */
@ExtendWith(Mocks.class)
class CTabFolderCloseTargetsTheTabTest {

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

    private static Event closeOf(CTabFolder folder, int index) {
        Event e = new Event();
        e.index = index;
        e.itemId = FlutterBridge.id(folder.getItem(index));
        return e;
    }

    @Test
    void aSecondCloseOfTheSameTabClosesNothingElse() {
        Shell shell = Mocks.shell();
        CTabFolder folder = new CTabFolder(shell, SWT.CLOSE);
        CTabItem first = new CTabItem(folder, SWT.NONE);
        CTabItem second = new CTabItem(folder, SWT.NONE);
        CTabItem third = new CTabItem(folder, SWT.NONE);
        List<CTabItem> closed = new ArrayList<>();
        folder.addCTabFolder2Listener(new CTabFolder2Adapter() {
            @Override public void close(CTabFolderEvent e) { closed.add((CTabItem) e.item); }
        });
        DartCTabFolder impl = (DartCTabFolder) folder.getImpl();
        Event press = closeOf(folder, 1);

        CTabFolderHelper.handleClose(impl, press);
        CTabFolderHelper.handleClose(impl, press);

        assertThat(closed).containsExactly(second);
        assertThat(second.isDisposed()).isTrue();
        assertThat(folder.getItems()).containsExactly(first, third);
    }

    @Test
    void aCloseNamesTheTabByIdWhereverItNowSits() {
        Shell shell = Mocks.shell();
        CTabFolder folder = new CTabFolder(shell, SWT.CLOSE);
        CTabItem first = new CTabItem(folder, SWT.NONE);
        CTabItem second = new CTabItem(folder, SWT.NONE);
        DartCTabFolder impl = (DartCTabFolder) folder.getImpl();
        Event closeSecond = closeOf(folder, 1);
        closeSecond.index = 0;

        CTabFolderHelper.handleClose(impl, closeSecond);

        assertThat(second.isDisposed()).isTrue();
        assertThat(first.isDisposed()).isFalse();
    }

    @Test
    void aCloseWithoutAnIdStillClosesTheTabAtItsIndex() {
        Shell shell = Mocks.shell();
        CTabFolder folder = new CTabFolder(shell, SWT.CLOSE);
        CTabItem first = new CTabItem(folder, SWT.NONE);
        CTabItem second = new CTabItem(folder, SWT.NONE);
        DartCTabFolder impl = (DartCTabFolder) folder.getImpl();
        Event e = new Event();
        e.index = 1;

        CTabFolderHelper.handleClose(impl, e);

        assertThat(second.isDisposed()).isTrue();
        assertThat(first.isDisposed()).isFalse();
    }
}
