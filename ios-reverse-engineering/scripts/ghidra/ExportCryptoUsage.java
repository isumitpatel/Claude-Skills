// ExportCryptoUsage.java — Ghidra headless script
// Identifies crypto function usage, decompiles crypto-calling functions, flags weak patterns.
// Usage: analyzeHeadless ... -postScript ExportCryptoUsage.java <output-dir>

import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import java.io.*;
import java.util.regex.*;

public class ExportCryptoUsage extends GhidraScript {

    private static final String[] CRYPTO_SYMBOLS = {
        "CCCrypt", "CCHmac", "CC_MD5", "CC_SHA1", "CC_SHA256", "CC_SHA512",
        "SecKeyEncrypt", "SecKeyDecrypt", "SecKeyCreateRandomKey",
        "SecKeyCreateSignature", "SecKeyVerifySignature",
        "SecItemAdd", "SecItemUpdate", "SecItemCopyMatching", "SecItemDelete",
        "kSecAttrAccessible", "kSecClass",
        "CommonCrypto", "CryptoKit", "CryptoSwift",
        "AES", "RSA", "HMAC", "PBKDF", "Argon2",
        "kCCAlgorithmAES", "kCCAlgorithmDES", "kCCAlgorithm3DES",
        "kCCOptionECBMode", "kCCOptionPKCS7Padding"
    };

    private static final String[] WEAK_PATTERNS = {
        "CC_MD5", "kCCAlgorithmDES", "kCCOptionECBMode",
        "MD5", "DES", "ECB", "RC4"
    };

    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        String outputDir = args.length > 0 ? args[0] : "/tmp/ghidra-output";

        File outDir = new File(outputDir);
        outDir.mkdirs();

        PrintWriter writer = new PrintWriter(new FileWriter(new File(outDir, "crypto-usage.txt")));
        PrintWriter weakWriter = new PrintWriter(new FileWriter(new File(outDir, "crypto-weak.txt")));

        DecompInterface decomp = new DecompInterface();
        decomp.openProgram(currentProgram);

        FunctionIterator funcs = currentProgram.getFunctionManager().getFunctions(true);
        int cryptoCount = 0;
        int weakCount = 0;

        while (funcs.hasNext() && !monitor.isCancelled()) {
            Function func = funcs.next();
            String funcName = func.getName();

            boolean isCrypto = false;
            for (String sym : CRYPTO_SYMBOLS) {
                if (funcName.contains(sym)) { isCrypto = true; break; }
            }
            if (!isCrypto) continue;

            DecompileResults results = decomp.decompileFunction(func, 30, monitor);
            if (!results.decompileCompleted()) continue;

            String code = results.getDecompiledFunction().getC();
            writer.println("═══ " + funcName + " @ " + func.getEntryPoint() + " ═══");
            writer.println(code);
            writer.println();
            cryptoCount++;

            // Check for weak patterns
            for (String weak : WEAK_PATTERNS) {
                if (code.contains(weak)) {
                    weakWriter.println("[WEAK] " + weak + " found in " + funcName
                            + " @ " + func.getEntryPoint());
                    weakCount++;
                }
            }
        }

        writer.close();
        weakWriter.close();
        decomp.dispose();
        println("Crypto analysis: " + cryptoCount + " crypto functions, " + weakCount + " weak patterns");
    }
}
