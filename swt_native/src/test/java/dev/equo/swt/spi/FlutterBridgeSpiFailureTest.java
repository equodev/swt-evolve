package dev.equo.swt.spi;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;

import java.util.ArrayList;
import java.util.List;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

class FlutterBridgeSpiFailureTest {

    @AfterEach
    void forgetTheListener() {
        FlutterBridgeSpi.registerFailureListener((where, failure) -> {});
    }

    @Test
    void theHostsListenerGetsWhatWasBeingDoneAndTheFailureItself() {
        List<Object> reported = new ArrayList<>();
        FlutterBridgeSpi.registerFailureListener((where, failure) -> {
            reported.add(where);
            reported.add(failure);
        });
        IllegalStateException failure = new IllegalStateException("socket closed");

        FlutterBridgeSpi.reportFailure("sending a message", failure);

        assertThat(reported).containsExactly("sending a message", failure);
    }

    @Test
    void aListenerThatThrowsDoesNotReachTheCaller() {
        FlutterBridgeSpi.registerFailureListener((where, failure) -> {
            throw new IllegalArgumentException("listener");
        });

        assertThatCode(() -> FlutterBridgeSpi.reportFailure("sending a message", new IllegalStateException()))
                .doesNotThrowAnyException();
    }

    @Test
    void aListenerBuiltAgainstAnotherVersionDoesNotReachTheCaller() {
        FlutterBridgeSpi.registerFailureListener((where, failure) -> {
            throw new NoSuchMethodError("listener");
        });

        assertThatCode(() -> FlutterBridgeSpi.reportFailure("sending a message", new IllegalStateException()))
                .doesNotThrowAnyException();
    }
}
