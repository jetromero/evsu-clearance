import java.nio.file.*;
import java.security.*;
import java.security.cert.X509Certificate;
import java.util.*;
import java.io.*;

/** Read Java properties exactly as Gradle does. Never print passwords or keys. */
class AndroidReleaseCheck {
    public static void main(String[] args) {
        try {
            Path root = Path.of(args[0]).toAbsolutePath();
            Properties props = new Properties();
            try (var input = Files.newInputStream(root.resolve("android/key.properties"))) {
                props.load(input);
            }
            for (String name : List.of("storeFile", "storePassword", "keyAlias", "keyPassword")) {
                if (props.getProperty(name, "").isBlank()) throw new Exception();
            }
            Path store = Path.of(props.getProperty("storeFile"));
            if (!store.isAbsolute()) store = root.resolve("android/app").resolve(store);
            if (!Files.isRegularFile(store)) throw new Exception();
            String alias = props.getProperty("keyAlias");
            if (alias.equalsIgnoreCase("androiddebugkey") ||
                    store.getFileName().toString().equalsIgnoreCase("debug.keystore")) throw new Exception();
            KeyStore keys = KeyStore.getInstance(store.toFile(), props.getProperty("storePassword").toCharArray());
            if (!(keys.getKey(alias, props.getProperty("keyPassword").toCharArray()) instanceof PrivateKey)) throw new Exception();
            X509Certificate cert = (X509Certificate) keys.getCertificate(alias);
            cert.checkValidity();
            if (cert.getSubjectX500Principal().getName().toLowerCase(Locale.ROOT).contains("cn=android debug")) throw new Exception();
            System.out.println(HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(cert.getEncoded())));
        } catch (Exception error) {
            System.err.println("Release signing validation failed. Check the keystore path, alias, passwords and certificate validity; a debug key is forbidden.");
            System.exit(1);
        }
    }
}
