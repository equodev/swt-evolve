package dev.equo.swt;

import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.net.URL;
import java.net.URLClassLoader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.ServiceLoader;
import java.util.jar.JarEntry;
import java.util.jar.JarOutputStream;
import java.util.stream.Collectors;
import java.util.stream.Stream;

/**
 * A fragment that carries an {@link ExternalBundleProvider} and its app, as a jar or a directory,
 * for a provider's tests: the provider's compiled output plus the app's files, loaded the way Evolve
 * loads it, through {@link ServiceLoader}, with the provider's classes defined from the fragment so
 * that their code source is the fragment.
 */
public final class ProviderFragment implements AutoCloseable {

    private final File location;
    private final ChildFirst loader;

    private ProviderFragment(File location, String providerPackage) throws IOException {
        this.location = location;
        this.loader = new ChildFirst(location.toURI().toURL(), providerPackage + ".");
    }

    /** The fragment as a directory under {@code dir}: {@code provider}'s output, plus {@code files}. */
    public static ProviderFragment directory(Path dir, Class<?> provider, Map<String, String> files) throws IOException {
        Path root = Files.createDirectories(dir.resolve("fragment"));
        copyOutput(provider, root);
        for (Map.Entry<String, String> file : files.entrySet()) {
            Path out = root.resolve(file.getKey());
            Files.createDirectories(out.getParent());
            Files.write(out, file.getValue().getBytes(StandardCharsets.UTF_8));
        }
        return new ProviderFragment(root.toFile(), provider.getPackage().getName());
    }

    /** The same fragment packed as a jar under {@code dir}. */
    public static ProviderFragment jar(Path dir, Class<?> provider, Map<String, String> files) throws IOException {
        Path root = directory(Files.createDirectories(dir.resolve("unpacked")), provider, files).location.toPath();
        File jar = dir.resolve("fragment.jar").toFile();
        try (JarOutputStream out = new JarOutputStream(Files.newOutputStream(jar.toPath()));
             Stream<Path> walk = Files.walk(root)) {
            for (Path file : walk.filter(Files::isRegularFile).collect(Collectors.toList())) {
                out.putNextEntry(new JarEntry(root.relativize(file).toString().replace(File.separatorChar, '/')));
                Files.copy(file, out);
                out.closeEntry();
            }
        }
        return new ProviderFragment(jar, provider.getPackage().getName());
    }

    public File location() {
        return location;
    }

    /** The providers of {@code spi} this fragment registers, instantiated from the fragment. */
    public <S> List<S> providers(Class<S> spi) {
        List<S> found = new ArrayList<>();
        for (S provider : ServiceLoader.load(spi, loader)) {
            if (provider.getClass().getClassLoader() == loader) {
                found.add(provider);
            }
        }
        return found;
    }

    /** Overwrites the jar with other bytes of the same length and time, so only a launch that opens it can tell. */
    public void corruptKeepingSizeAndTime() throws IOException {
        long length = location.length();
        long time = location.lastModified();
        try (OutputStream out = Files.newOutputStream(location.toPath())) {
            out.write(new byte[(int) length]);
        }
        location.setLastModified(time);
    }

    @Override
    public void close() throws IOException {
        loader.close();
    }

    /** Runs {@code body} with {@code user.home} pointing at {@code home}. */
    public static <T> T withHome(Path home, IoSupplier<T> body) throws IOException {
        String previous = System.getProperty("user.home");
        System.setProperty("user.home", home.toString());
        try {
            return body.get();
        } finally {
            System.setProperty("user.home", previous);
        }
    }

    public interface IoSupplier<T> {
        T get() throws IOException;
    }

    /** Copies the classes and resources the provider's own classes and services file come from. */
    private static void copyOutput(Class<?> provider, Path root) throws IOException {
        Path classes;
        try {
            classes = Paths.get(provider.getProtectionDomain().getCodeSource().getLocation().toURI());
        } catch (Exception e) {
            throw new IOException("cannot tell where " + provider.getName() + " loads from", e);
        }
        String packagePath = provider.getPackage().getName().replace('.', '/');
        copyTree(classes.resolve(packagePath), root.resolve(packagePath));
        for (String spi : new String[] {"dev.equo.swt.ExternalBundleProvider", "dev.equo.swt.ExternalWebBundleProvider"}) {
            URL services = provider.getClassLoader().getResource("META-INF/services/" + spi);
            if (services != null) {
                Path out = root.resolve("META-INF/services/" + spi);
                Files.createDirectories(out.getParent());
                try (java.io.InputStream in = services.openStream()) {
                    Files.copy(in, out);
                }
            }
        }
    }

    private static void copyTree(Path from, Path to) throws IOException {
        try (Stream<Path> walk = Files.walk(from)) {
            for (Path file : walk.filter(Files::isRegularFile).collect(Collectors.toList())) {
                Path out = to.resolve(from.relativize(file).toString());
                Files.createDirectories(out.getParent());
                Files.copy(file, out);
            }
        }
    }

    /** Defines the provider's package from the fragment; everything else (Evolve, the SPI) from the test's loader. */
    private static final class ChildFirst extends URLClassLoader {
        private final String prefix;

        ChildFirst(URL fragment, String prefix) {
            super(new URL[] {fragment}, ProviderFragment.class.getClassLoader());
            this.prefix = prefix;
        }

        @Override
        protected Class<?> loadClass(String name, boolean resolve) throws ClassNotFoundException {
            if (!name.startsWith(prefix)) {
                return super.loadClass(name, resolve);
            }
            synchronized (getClassLoadingLock(name)) {
                Class<?> c = findLoadedClass(name);
                if (c == null) {
                    c = findClass(name);
                }
                if (resolve) {
                    resolveClass(c);
                }
                return c;
            }
        }
    }
}
