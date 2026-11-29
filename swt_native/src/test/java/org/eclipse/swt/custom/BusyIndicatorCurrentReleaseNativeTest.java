package org.eclipse.swt.custom;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.util.concurrent.CompletableFuture;
import java.util.concurrent.FutureTask;
import java.util.concurrent.atomic.AtomicBoolean;

import org.eclipse.swt.SWT;
import org.eclipse.swt.SWTException;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Mocks;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;

/**
 * What SWT 3.134's BusyIndicator does when the display goes away: while a {@link
 * BusyIndicator#showWhile(java.util.concurrent.Future)} waits, or during the runnable of {@link
 * BusyIndicator#showWhile(Display, Runnable)}. Older releases do neither the same way, so these run from 3.134.
 */
@Tag("native-unit")
@ExtendWith(Mocks.class)
class BusyIndicatorCurrentReleaseNativeTest {

    private Display display;
    private final AtomicBoolean disposed = new AtomicBoolean();

    @BeforeEach
    void setUp() {
        display = Mocks.display();
        doReturn(new Shell[0]).when(display.getImpl()).getShells();
        doAnswer(invocation -> disposed.get()).when(display.getImpl()).isDisposed();
    }

    @AfterEach
    void tearDown() {
        doReturn(null).when(display.getImpl()).getShells();
        doReturn(false).when(display.getImpl()).isDisposed();
        doReturn(false).when(display.getImpl()).readAndDispatch();
        org.mockito.Mockito.doNothing().when(display.getImpl()).asyncExec(any());
    }

    @Test
    void theWaitEndsWhenTheDisplayIsDisposedAndTheLateCompletionIsIgnored() {
        CompletableFuture<String> future = new CompletableFuture<>();
        doAnswer(invocation -> {
            disposed.set(true);
            return false;
        }).when(display.getImpl()).readAndDispatch();

        BusyIndicator.showWhile(future);
        assertThat(future).isNotDone();
        verify(display.getImpl(), times(1)).getShells();

        future.complete("late");
        verify(display.getImpl(), never()).asyncExec(any());
    }

    @Test
    void aWakeRefusedByADisplayGoingAwayIsIgnored() {
        CompletableFuture<String> future = new CompletableFuture<>();
        doThrow(new SWTException(SWT.ERROR_DEVICE_DISPOSED)).when(display.getImpl()).asyncExec(any());
        doAnswer(invocation -> {
            future.complete("done");
            return false;
        }).when(display.getImpl()).readAndDispatch();

        BusyIndicator.showWhile(future);
        assertThat(future).isDone();
        verify(display.getImpl()).asyncExec(any());
    }

    @Test
    void aPlainFutureIsPolledWhileItIsPendingAndTheDisplayIsAlive() {
        FutureTask<String> task = new FutureTask<>(() -> "done");
        doAnswer(invocation -> {
            disposed.set(true);
            return false;
        }).when(display.getImpl()).readAndDispatch();
        BusyIndicator.showWhile(task);
        ArgumentCaptor<Runnable> timer = ArgumentCaptor.forClass(Runnable.class);
        verify(display.getImpl()).timerExec(eq(10), timer.capture());
        Runnable poll = timer.getValue();

        org.mockito.Mockito.clearInvocations(display.getImpl());
        poll.run();
        verify(display.getImpl(), never()).timerExec(anyInt(), any());

        disposed.set(false);
        poll.run();
        verify(display.getImpl()).timerExec(10, poll);

        task.run();
        org.mockito.Mockito.clearInvocations(display.getImpl());
        poll.run();
        verify(display.getImpl(), never()).timerExec(anyInt(), any());
    }

    @Test
    void aDisplayDisposedByTheRunnableIsNotCleared() {
        Display own = mock(Display.class);
        when(own.getShells()).thenReturn(new Shell[0]);
        BusyIndicator.showWhile(own, () -> when(own.isDisposed()).thenReturn(true));
        verify(own, times(1)).getShells();
    }
}
