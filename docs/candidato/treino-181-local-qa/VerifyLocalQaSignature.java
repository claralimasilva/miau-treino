import com.android.apksig.ApkVerifier;
import java.io.File;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.HexFormat;
import java.util.List;

/** Offline verifier using the Android SDK apksig implementation. */
class VerifyLocalQaSignature {
    private static final HexFormat HEX = HexFormat.of();

    public static void main(String[] args) throws Exception {
        if (args.length != 2 || !args[1].matches("[a-f0-9]{64}")) {
            throw new IllegalArgumentException("APK and independent QA DER digest required");
        }
        byte[] approved = HEX.parseHex(args[1]);
        ApkVerifier.Result verified = new ApkVerifier.Builder(new File(args[0])).build().verify();
        if (!verified.isVerified() || verified.containsErrors()
                || verified.isVerifiedUsingV31Scheme()
                || !verified.getV31SchemeSigners().isEmpty()
                || !verified.getV1SchemeIgnoredSigners().isEmpty()
                || verified.isSourceStampVerified()
                || verified.getSourceStampInfo() != null) {
            throw new SecurityException("Signer verification, rotation or source stamp rejected");
        }
        match(verified.getSignerCertificates(), approved);
        if (verified.isVerifiedUsingV1Scheme()) {
            match(verified.getV1SchemeSigners().stream().map(s -> s.getCertificate()).toList(), approved);
        }
        if (verified.isVerifiedUsingV2Scheme()) {
            match(verified.getV2SchemeSigners().stream().map(s -> s.getCertificate()).toList(), approved);
        }
        if (verified.isVerifiedUsingV3Scheme()) {
            match(verified.getV3SchemeSigners().stream().map(s -> s.getCertificate()).toList(), approved);
        }
        if (!verified.isVerifiedUsingV2Scheme() && !verified.isVerifiedUsingV3Scheme()) {
            throw new SecurityException("Expected a modern verified APK signature");
        }
        var lineage = verified.getSigningCertificateLineage();
        if (lineage != null) {
            match(lineage.getCertificatesInLineage(), approved);
        }
        System.out.println("PASS: exactly the independently approved DER certificate in each verified scheme");
    }

    private static void match(List<X509Certificate> certificates, byte[] expected) throws Exception {
        if (certificates.size() != 1) {
            throw new SecurityException("Unexpected number of APK signing certificates");
        }
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(certificates.get(0).getEncoded());
        if (!MessageDigest.isEqual(digest, expected)) {
            throw new SecurityException("APK signing certificate differs from disposable QA certificate");
        }
    }
}
