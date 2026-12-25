import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import org.apache.hadoop.conf.Configuration;
import org.apache.hadoop.fs.FileSystem;
import org.apache.hadoop.fs.Path;
import org.apache.hadoop.fs.permission.FsPermission;
import org.apache.hadoop.io.nativeio.NativeIO;
import org.apache.hadoop.util.NativeCodeLoader;
import org.apache.hadoop.util.VersionInfo;

public final class NativeCheck {
    private static void check(boolean ok, String reason) {
        if (!ok) throw new IllegalStateException(reason);
    }

    public static void main(String[] args) throws Exception {
        check(Runtime.version().feature() == 21 && "64".equals(System.getProperty("sun.arch.data.model")), "JVM");
        check("3.4.2".equals(VersionInfo.getVersion()), "Hadoop version");
        check(NativeCodeLoader.isNativeCodeLoaded() && NativeIO.isAvailable(), "Native Hadoop unavailable");
        File dll = new File(System.getenv("HADOOP_HOME"), "bin/hadoop.dll");
        check(Files.isSameFile(dll.toPath(), new File(NativeCodeLoader.getLibraryName()).toPath()), "Unexpected DLL");
        Path dir = new Path(Files.createTempDirectory("h342").toUri());
        Path child = new Path(dir, "checkpoint");
        Path tmp = new Path(child, "pending");
        Path target = new Path(child, "committed");
        byte[] data = "native-test".getBytes(StandardCharsets.UTF_8);
        try (FileSystem fs = FileSystem.getLocal(new Configuration(false))) {
            check(fs.mkdirs(child, new FsPermission("700")), "mkdir");
            fs.setPermission(child, new FsPermission("700"));
            check(fs.getFileStatus(child).getPermission().getUserAction().implies(
                    org.apache.hadoop.fs.permission.FsAction.ALL), "owner access");
            try (var stream = fs.create(tmp, false)) {
                stream.write(data);
                stream.hflush();
            }
            check(fs.rename(tmp, target), "rename");
            check(fs.listStatus(child).length == 1 && !fs.exists(tmp), "listing");
            try (var in = fs.open(target)) {
                check(java.util.Arrays.equals(data, in.readAllBytes()), "readback");
            }
            check(fs.delete(target, false) && fs.delete(child, false) && fs.delete(dir, false), "cleanup");
        }
        System.out.println("PASS Hadoop 3.4.2 JNI and local checkpoint-style IO on Java 21 x64");
    }
}
