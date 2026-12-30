package dev.equo.swt;

import dev.equo.swt.comm.CommService;
import org.eclipse.swt.graphics.DartImage;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.widgets.*;

import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.WeakHashMap;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;

/**
 * Bridge for GC(Image) operations. When Flutter is ready, sends the original image as a VImage
 * on imageInit. Call sendGcDispose() when GC operations are done to trigger rendering. The result
 * PNG is delivered via onImageResult callback.
 *
 * <p>If the Display already has a live, shared Flutter engine ({@link FlutterBridge#resolveDisplayGcComm}),
 * this piggybacks on it via a {@code GC/create} handshake instead of starting a headless view.
 *
 * GC ops (drawLine, drawRect, etc.) arrive from Java before Flutter has registered
 * its listeners.  We queue them here and flush in order after imageInit is sent,
 * guaranteeing they reach the GCDrawer.standalone after _registerOps() ran.
 */
public class GCImageDrawer extends EmbeddedBridge {

    // Bound on the wait for the engine's ClientReady handshake in initFlutterView(). That wait was
    // previously unbounded (a bare .thenRun() on the ClientReady future): if the target engine —
    // shared Display engine or isolated off-screen one — never answers (crashed, dead comm, GLX
    // context lost), the Java caller hung forever with no escape hatch, unlike the render-result
    // wait in DartImage#getImageData(int) which was always bounded. See the MR history for this fix.
    private static final long CLIENT_READY_TIMEOUT_SECONDS = 10;

    private static volatile boolean nativeWindowAvailable = true;

    // Both set from initFlutterView, which can run on a different thread than whatever created
    // this drawer — volatile for cross-thread visibility.
    private volatile long ctx;
    private volatile long gcId;
    // Resolved once here (not re-resolved in sendGcDispose) so gcDispose always targets the same
    // comm that received GC/create/imageInit/ops — a fresh resolve could pick a different comm if
    // Display state changed meanwhile, stranding gcDispose on a channel nothing is listening on.
    private volatile CommService resolvedComm;
    // Recorded by initFlutterView, consumed by start().
    private volatile Image dartImage;
    private volatile Consumer<ByteBuffer> onImageResult;
    private boolean started;
    /** What the image held when its drawer started, as a hash; 0 when it cannot be named (see {@link #baseKey}). */
    private long baseKey;

    /** Only images this small are named by content: hashing a large one's pixels would cost more than it saves. */
    static final int MAX_KEYED_PIXELS = 128 * 128;

    /** Content keys fit 52 bits, which a web client reads exactly. */
    private static final long KEY_BITS = (1L << 52) - 1;

    /** Ops buffered until Flutter's GCDrawer listeners are registered. */
    private final List<Runnable> pendingOps = new ArrayList<>();
    private boolean opsReady = false;
    /** Nothing on the Flutter side will ever take this drawer's ops. */
    private boolean gaveUp = false;
    /** Run once this drawer's queued ops have been sent, or dropped. */
    private final List<Runnable> afterOps = new ArrayList<>();
    /** Drawers whose queued ops have not been sent yet. */
    private static final java.util.Set<GCImageDrawer> holdingOps = java.util.Collections.synchronizedSet(new java.util.HashSet<>());

    /** The id the Flutter side addresses this drawer's GC frames to. */
    public long channelId() {
        return gcId;
    }

    public GCImageDrawer() {
        super(null);
    }

    /**
     * Loads the native library the isolated off-screen engine runs on. Only that engine needs it: a
     * drawer on the Display's shared comm never touches it, and extracting it costs the first GC close
     * to a second.
     */
    private static boolean loadNativeLibrary() {
        // Headless web/test mode (-Ddev.equo.swt.loadLibrary=false): do NOT spin up the native off-screen
        // Flutter engine. On the Linux CI container the library is simply absent (initialize() throws), but
        // on a macOS dev machine it IS present and its IOSurface init intermittently hard-aborts the JVM
        // (SIGABRT "_iosConnectInitalize unable to open IOSurface kernel service"), making the web suite
        // flaky. Skip it and degrade gracefully — GC-to-Image pixel readback just won't be produced (those
        // tests are method-blacklisted). Desk mode leaves loadLibrary unset, so it still loads normally.
        if ("false".equals(System.getProperty("dev.equo.swt.loadLibrary"))) {
            nativeWindowAvailable = false;
            return false;
        }
        try {
            FlutterLibraryLoader.initialize();
        } catch (Throwable t) {
            // The native Flutter GC library isn't available (e.g. the headless CI container). Degrade
            // gracefully so GC-to-Image operations cancel instead of throwing; results that depend on
            // actual off-screen rendering (pixel readback) simply won't be produced.
            nativeWindowAvailable = false;
        }
        return nativeWindowAvailable;
    }

    @Override
    public int hashCode() {
        return (int) gcId;
    }

    @Override
    protected CommService comm() {
        return resolvedComm != null ? resolvedComm : super.comm();
    }

    /**
     * Queue a send op.  If Flutter is already ready the op runs immediately;
     * otherwise it is appended to the pending list and flushed by flushOps().
     */
    public synchronized void queueOp(Runnable op) {
        // Held, it would keep this drawer among those every Image release waits for, forever.
        if (gaveUp) return;
        if (opsReady) {
            op.run();
        } else {
            pendingOps.add(op);
            holdingOps.add(this);
        }
    }

    /**
     * Runs {@code then} once every op queued so far on any drawer has been sent. Releasing an
     * Image's render must wait for this: a drawer that has not started yet may hold a draw of it,
     * which would otherwise reach the render side after the release and draw nothing.
     */
    public static void afterQueuedOps(Runnable then) {
        FlutterBridge.flushOpBatches();
        List<GCImageDrawer> waiting;
        synchronized (holdingOps) {
            waiting = new ArrayList<>(holdingOps);
        }
        if (waiting.isEmpty()) {
            then.run();
            return;
        }
        java.util.concurrent.atomic.AtomicInteger left = new java.util.concurrent.atomic.AtomicInteger(waiting.size());
        Runnable countDown = () -> {
            if (left.decrementAndGet() == 0) then.run();
        };
        for (GCImageDrawer drawer : waiting) drawer.whenOpsGone(countDown);
    }

    private synchronized void whenOpsGone(Runnable r) {
        if (opsReady || pendingOps.isEmpty()) r.run();
        else afterOps.add(r);
    }

    /** Gives up on rendering: the Image's waiters are woken, and ops queued from now on are dropped. */
    private void giveUp(Image dartImage) {
        synchronized (this) {
            gaveUp = true;
            pendingOps.clear();
        }
        cancelAndWake(dartImage);
        opsGone();
    }

    private void opsGone() {
        holdingOps.remove(this);
        List<Runnable> run;
        synchronized (this) {
            run = new ArrayList<>(afterOps);
            afterOps.clear();
        }
        for (Runnable r : run) r.run();
    }

    /**
     * Send all buffered ops in order and mark the drawer as ready so future
     * calls to queueOp() are dispatched immediately.
     * Must be called after imageInit has been sent (from the clientReady thread).
     */
    private synchronized void flushOps() {
        opsReady = true;
        for (Runnable op : pendingOps) {
            op.run();
        }
        pendingOps.clear();
        opsGone();
    }

    public void initFlutterView(long gcId, Image dartImage, Consumer<ByteBuffer> onImageResult) {
        this.gcId = gcId;
        this.dartImage = dartImage;
        this.onImageResult = onImageResult;
        // Assigned synchronously, before any caller could possibly observe this drawer instance —
        // sendGcDispose() reads the same field later, with no window where it could be unset.
        // Resolving is free; start() is what puts anything on the comm.
        resolvedComm = resolveSharedComm(dartImage);
        // Said here rather than when the render lands: from this point the pixels are the render
        // side's, and what this side holds is the buffer init() allocated. A client sent that blank
        // keeps it, because a resource is referenced by name after its first delivery.
        if (resolvedComm != null && dartImage != null && dartImage.getImpl() instanceof DartImage) {
            ((DartImage) dartImage.getImpl())._renderOwnsPixels();
        }
    }

    /**
     * Stands the Flutter-side drawer up — ClientReady handshake, {@code GC/create},
     * {@code imageInit}, then the buffered ops. Deferred until something actually needs the drawn
     * pixels back, which is never before the GC is disposed (or a mid-draw snapshot is asked for):
     * doing it at GC creation put a handshake and the image on the Display's shared comm — the
     * channel the rest of the UI runs on — for every {@code new GC(image)}, even one whose drawing
     * is abandoned. Idempotent.
     */
    private synchronized void start() {
        if (started) return;
        started = true;
        long gcId = this.gcId;
        Image dartImage = this.dartImage;
        CommService comm = resolvedComm;
        if (comm == null && (!nativeWindowAvailable || !loadNativeLibrary())) {
            giveUp(dartImage);
            return;
        }
        // Serialized synchronously, before endDrawCycle mints this cycle's ref, so it captures the
        // Image as the GC found it. Deferring it would describe the Image by the render it has not
        // produced yet, leaving the render side waiting on its own output as its base.
        final byte[] imageInit = dartImage != null && dartImage.getImpl() instanceof DartImage
                ? Serializer.wireFields(((DartImage) dartImage.getImpl()).getValue()) : null;
        baseKey = dartImage != null && dartImage.getImpl() instanceof DartImage
                ? baseKey(((DartImage) dartImage.getImpl()).getValue()) : 0;
        if (comm != null) {
            // No handshake: frames apply one at a time in arrival order, a batch's entries too, so the
            // GC/create handler has built the drawer before anything sent after it is applied. In the
            // running flush's message, as the ops after them are.
            FlutterBridge.send(comm, 0, 0, WireTable.CHANNEL_GC_CREATE, ByteBuffer.allocate(8).putLong(gcId).array());
            if (imageInit != null) FlutterBridge.send(comm, WireTable.TYPE_GC, gcId, WireTable.CHANNEL_IMAGE_INIT, imageInit);
            flushOps();
            return;
        }
        // An isolated off-screen engine has to boot before it can be addressed at all.
        Java8.orTimeout(super.onReady(this, org.eclipse.swt.widgets.ClientReadyPayload.class), CLIENT_READY_TIMEOUT_SECONDS, TimeUnit.SECONDS)
                .whenComplete((ignored, err) -> {
                    if (err != null) {
                        System.err.println("[GCImageDrawer] Engine did not answer ClientReady within "
                                + CLIENT_READY_TIMEOUT_SECONDS + "s — off-screen GC will be a no-op: " + err);
                        giveUp(dartImage);
                        return;
                    }
                    try {
                        if (imageInit != null) comm().send(WireTable.TYPE_GC, gcId, WireTable.CHANNEL_IMAGE_INIT, imageInit);
                    } catch (Exception e) {
                        System.err.println("[GCImageDrawer] Failed to send imageInit: " + e.getMessage());
                    }
                    // Flush buffered GC ops (drawLine, drawRect, etc.) now that Flutter's
                    // GCDrawer.standalone has registered its listeners.
                    flushOps();
                });
        try {
            ctx = FlutterNative.initialize(comm().getPort(), 0, gcId, widgetName(this), "", 0, 0, 0, 0);
        } catch (Error e) {
            nativeWindowAvailable = false;
            System.err.println("[GCImageDrawer] Native Flutter window unavailable — off-screen GC will be a no-op: " + e.getMessage());
            giveUp(dartImage);
        }
    }

    /** The Display's shared engine comm if one is live for {@code dartImage}'s Device, or null
     *  if there is none (embed mode, or the Device isn't a Display) — see
     *  {@link FlutterBridge#resolveDisplayGcComm}. */
    private static CommService resolveSharedComm(Image dartImage) {
        if (dartImage == null || dartImage.isDisposed() || !(dartImage.getDevice() instanceof Display)) {
            return null;
        }
        return FlutterBridge.resolveDisplayGcComm((Display) dartImage.getDevice());
    }

    private static void cancelAndWake(Image dartImage) {
        if (dartImage != null && dartImage.getImpl() instanceof org.eclipse.swt.graphics.DartImage) {
            ((org.eclipse.swt.graphics.DartImage) dartImage.getImpl()).cancelRenderFuture();
        }
    }

    /**
     * Called from DartGC.destroy() — signals Flutter that GC operations are done, which is what
     * makes it render, and hands over the ref that render will live under. Starts the drawer, since
     * nothing has stood it up before now. Nothing comes back and nothing is waited for: the ref is
     * minted here, so the Image can treat the picture as Flutter-owned the moment this returns, and
     * the pixels are pulled across later only if some caller reads them
     * ({@link org.eclipse.swt.graphics.GCHelper#fetchRemotePixels}).
     *
     * @param needsPixelsForMirror this side has a native {@code SwtImage} mirror that has to be
     *                             filled with real bytes, so ask for the PNG anyway.
     * @return whether pixels are on their way back, i.e. whether the caller must wait for them.
     */
    public boolean endDrawCycle(boolean needsPixelsForMirror) {
        return endDrawCycle(needsPixelsForMirror, 0L);
    }

    /**
     * {@link #endDrawCycle(boolean)}, for the GC that drew the render: the render is named by what
     * it shows, so the client can reuse the pixels of one that showed the same.
     */
    public boolean endDrawCycle(boolean needsPixelsForMirror, org.eclipse.swt.graphics.DartGC gc) {
        return endDrawCycle(needsPixelsForMirror, FlutterBridge.paintContent(gc));
    }

    private boolean endDrawCycle(boolean needsPixelsForMirror, long drawn) {
        start();
        // Only the shared engine can own the picture: an isolated off-screen engine has its own
        // image cache, which the Display's engine cannot resolve a ref against.
        boolean flutterOwns = resolvedComm != null;
        boolean wantPixels = needsPixelsForMirror || !flutterOwns;
        CommService c = flutterOwns ? resolvedComm : super.comm();
        // Ref 0 means retain nothing there, since nothing here could read or release it.
        long remoteRef = flutterOwns ? org.eclipse.swt.graphics.GCHelper.nextRemoteRef() : 0L;
        if (wantPixels) {
            c.on(WireTable.TYPE_GC, gcId, WireTable.CHANNEL_IMAGE_RESULT, ByteBuffer.class, bytes -> {
                c.remove(WireTable.TYPE_GC, gcId, WireTable.CHANNEL_IMAGE_RESULT); // the shared comm outlives this one-shot render
                Consumer<ByteBuffer> sink = onImageResult;
                if (sink != null) sink.accept(bytes);
            });
        }
        long contentKey = remoteRef != 0 ? contentKey(baseKey, drawn) : 0;
        GcWire.Dispose dispose = GcWire.Dispose.ofImage(remoteRef, wantPixels, false, contentKey);
        if (!FlutterBridge.flushBufferedOpsWith(this, dispose)) {
            queueOp(() -> c.send(WireTable.TYPE_GC, gcId, WireTable.CHANNEL_GC_DISPOSE, dispose.encode()));
        }
        Image image = dartImage;
        if (image == null || remoteRef == 0) return wantPixels;
        if (image.isDisposed()) {
            // The Image was abandoned mid-construction (its drawer threw), so nothing will ever
            // dispose it and release the ref the render is about to register. Release it here.
            queueOp(() -> c.send(0, 0, WireTable.CHANNEL_IMAGE_RELEASE_REMOTE_REF, ByteBuffer.allocate(8).putLong(remoteRef).array()));
        } else if (image.getImpl() instanceof DartImage) {
            DartImage dart = (DartImage) image.getImpl();
            // Its pixels change, so a client must be sent the image again, not just its name.
            Serializer.forgetResource(dart.getValue());
            dart._adoptRemoteRender(remoteRef, c, RenderedPixels.key(contentKey));
            // The render is this client's alone: a page that connects later holds nothing under its ref.
            RenderCopies.drawn(image, remoteRef, c);
        }
        return wantPixels;
    }

    /**
     * What the image shows once {@code gc}'s drawing so far is rendered over what it started from:
     * {@link #contentKey} of the two, at the current raster scale (see {@link RenderedPixels#key}).
     * Starts the drawer, which names the start.
     */
    public long renderedKey(org.eclipse.swt.graphics.DartGC gc) {
        start();
        return RenderedPixels.key(contentKey(baseKey, FlutterBridge.paintContent(gc)));
    }

    /** The key of a render that drew {@code drawn} over a base named {@code base}; 0 when either is unnamed. */
    static long contentKey(long base, long drawn) {
        if (base == 0 || drawn == 0) return 0;
        long key = Fnv.ofLong(Fnv.ofLong(Fnv.EMPTY, base), drawn) & KEY_BITS;
        return key == 0 ? 1 : key;
    }

    /** Whether an image of {@code width} x {@code height} is small enough to be keyed by its pixels. */
    static boolean keyedSize(int width, int height) {
        return width > 0 && height > 0 && (long) width * height <= MAX_KEYED_PIXELS;
    }

    /**
     * What a GC on {@code image} starts from, as a hash: its size, background and pixels. 0 for one
     * that starts from a render, a file or an SVG, whose pixels this side does not hold, and for one
     * larger than {@link #MAX_KEYED_PIXELS}.
     */
    static long baseKey(org.eclipse.swt.graphics.VImage image) {
        if (image.getRemoteRef() != null || image.getFilename() != null || image.getSvgContent() != null) return 0;
        int width = image.getWidth(), height = image.getHeight();
        if (!keyedSize(width, height)) return 0;
        long h = Fnv.ofLong(Fnv.ofLong(Fnv.EMPTY, width), height);
        org.eclipse.swt.graphics.Color background = image.getBackground();
        h = Fnv.ofLong(h, background == null || background.isDisposed() ? -1 : background.getRGB().hashCode());
        org.eclipse.swt.graphics.ImageData data = image.getImageData();
        if (data == null) return Fnv.ofLong(h, -1);
        h = Fnv.ofLong(h, data.width);
        h = Fnv.ofLong(h, data.height);
        h = Fnv.ofLong(h, data.depth);
        h = Fnv.ofLong(h, data.bytesPerLine);
        h = Fnv.ofLong(h, data.transparentPixel);
        h = Fnv.ofLong(h, data.alpha);
        h = Fnv.of(h, data.data);
        h = Fnv.of(h, data.alphaData);
        h = Fnv.of(h, data.maskData);
        org.eclipse.swt.graphics.PaletteData palette = data.palette;
        if (palette != null) {
            h = Fnv.ofLong(h, palette.isDirect ? 1 : 0);
            h = Fnv.ofLong(Fnv.ofLong(Fnv.ofLong(h, palette.redMask), palette.greenMask), palette.blueMask);
            if (palette.colors != null) for (org.eclipse.swt.graphics.RGB rgb : palette.colors) h = Fnv.ofLong(h, rgb.hashCode());
        }
        return h == 0 ? 1 : h;
    }

    /**
     * Ends the cycle without adopting a render: ref 0 tells the Flutter side to render nothing and
     * tear itself down. Used when the drawing was abandoned but the drawer was already started.
     */
    public void sendGcDispose() {
        start();
        CommService c = resolvedComm != null ? resolvedComm : super.comm();
        GcWire.Dispose dispose = GcWire.Dispose.ofImage(0L, false, false);
        if (!FlutterBridge.flushBufferedOpsWith(this, dispose)) {
            queueOp(() -> c.send(WireTable.TYPE_GC, gcId, WireTable.CHANNEL_GC_DISPOSE, dispose.encode()));
        }
    }

    /**
     * Starts the drawer because a caller is about to block waiting for Flutter to answer one of the
     * buffered ops (see {@link FlutterBridge#flushOps}). Ops sit in {@code pendingOps} until the
     * Flutter side exists, so without this the caller waits out its whole timeout for a request that
     * never left Java — {@code GC.copyArea(Image, int, int)} is the one such op today.
     */
    public void startForPendingReply() {
        start();
        FlutterBridge.flushBufferedOps(this);
    }

    /**
     * Called from DartGC.destroy() instead of {@link #sendGcDispose()} when the drawing was
     * abandoned (the ImageGcDrawer threw): nothing will read the render, so an unstarted drawer
     * stays unstarted and its buffered ops are dropped. A drawer that was started still has a
     * Flutter-side counterpart, which only gcDispose tears down.
     */
    public synchronized void abandon() {
        if (started) {
            sendGcDispose();
        } else {
            FlutterBridge.discardBufferedOps(this);
            pendingOps.clear();
            opsGone();
        }
    }

    /**
     * Requests a one-off render of the current draw state without tearing down the drawer —
     * unlike {@link #sendGcDispose()}, listeners stay registered so more ops (and a later real
     * dispose, or another snapshot) still work afterward. Used so GC(Image)#getImageData()
     * reflects what's been drawn so far even when the GC hasn't been disposed yet — this backend
     * only paints in response to an explicit signal, unlike real SWT where GC draws are
     * immediately visible in the image.
     */
    public void requestRenderSnapshot(Consumer<ByteBuffer> onSnapshot) {
        start();
        // A drawer with no render side never answers; the caller would wait out its deadline.
        boolean noRenderSide;
        synchronized (this) {
            noRenderSide = gaveUp;
        }
        if (noRenderSide) {
            onSnapshot.accept(ByteBuffer.allocate(0));
            return;
        }
        FlutterBridge.flushBufferedOps(this);
        CommService c = resolvedComm != null ? resolvedComm : super.comm();
        c.on(WireTable.TYPE_GC, gcId, WireTable.CHANNEL_IMAGE_SNAPSHOT_RESULT, ByteBuffer.class, bytes -> {
            c.remove(WireTable.TYPE_GC, gcId, WireTable.CHANNEL_IMAGE_SNAPSHOT_RESULT);
            onSnapshot.accept(bytes);
            // The UI thread is parked waiting for this answer; without a wake it only notices on its
            // next timed park.
            Image image = dartImage;
            if (image != null && image.getDevice() instanceof Display && !((Display) image.getDevice()).isDisposed())
                ((Display) image.getDevice()).wake();
        });
        queueOp(() -> c.send(WireTable.TYPE_GC, gcId, WireTable.CHANNEL_RENDER_SNAPSHOT, null));
    }

    public void disposeView() {
        if (ctx == 0) return;
        FlutterNative.dispose(ctx);
        ctx = 0;
    }

    @Override
    protected long getHandle(Control control) {
        return 0;
    }

    @Override
    protected void setHandle(DartControl control, long view) {
    }

    @Override
    public Object container(DartComposite parent) {
        return null;
    }

    @Override
    public void reparent(DartControl control, Composite newParent) {
    }

    @Override
    public void destroy(DartWidget control) {
        super.destroy(control);
        disposeView();
    }

    @Override
    protected void destroyHandle(DartControl dartControl) {
    }

    @Override
    protected void sendSwtEvolveProperties() {
    }
}