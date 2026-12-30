package dev.equo.swt.harness;

import java.nio.ByteBuffer;

/** What a client answers to {@code Image/requestPixels}, for a comm that stands in for one. */
public final class PixelsAnswer {

    private PixelsAnswer() {
    }

    /** {@code png}, of a render drawn under {@code pick}, the doubles of its theme pick; {@code png} itself when it holds no pixels. */
    public static byte[] of(byte[] png, double... pick) {
        if (png == null || png.length == 0) return png;
        ByteBuffer answer = ByteBuffer.allocate(1 + 8 * pick.length + png.length).put((byte) pick.length);
        for (double number : pick) answer.putDouble(number);
        return answer.put(png).array();
    }
}
