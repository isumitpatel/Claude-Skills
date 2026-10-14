// ExportAPICalls.java — Ghidra headless script
// Finds networking API symbols, traces callers, extracts URLs from decompiled code.
// Usage: analyzeHeadless ... -postScript ExportAPICalls.java <output-dir>

import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import java.io.*;
import java.util.regex.*;

public class ExportAPICalls extends GhidraScript {

    private static final String[] NETWORK_SYMBOLS = {
        "URLSession", "dataTask", "downloadTask", "uploadTask",
        "URLRequest", "HTTPURLResponse", "URLResponse",
        "Alamofire", "AFHTTPSession", "AFURLSession",
        "NSURLConnection", "NSURLSession", "NSMutableURLRequest",
        "CFNetwork", "CFHTTPMessage", "CFStream",
        "GCDAsyncSocket", "CocoaAsyncSocket",
        "Moya", "MoyaProvider",
        "Apollo", "GraphQL"
    };

    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        String outputDir = args.length > 0 ? args[0] : "/tmp/ghidra-output";

        File outDir = new File(outputDir);
        outDir.mkdirs();

        PrintWriter writer = new PrintWriter(new FileWriter(new File(outDir, "api-calls.txt")));
        PrintWriter urlWriter = new PrintWriter(new FileWriter(new File(outDir, "urls-from-code.txt")));

        DecompInterface decomp = new DecompInterface();
        decomp.openProgram(currentProgram);

        // Find functions referencing network symbols
        SymbolTable symTab = currentProgram.getSymbolTable();
        FunctionManager funcMgr = currentProgram.getFunctionManager();

        int apiCount = 0;
        int urlCount = 0;

        FunctionIterator funcs = funcMgr.getFunctions(true);
        while (funcs.hasNext() && !monitor.isCancelled()) {
            Function func = funcs.next();
            String funcName = func.getName();

            boolean isNetworkFunc = false;
            for (String sym : NETWORK_SYMBOLS) {
                if (funcName.contains(sym)) { isNetworkFunc = true; break; }
            }
            if (!isNetworkFunc) continue;

            DecompileResults results = decomp.decompileFunction(func, 30, monitor);
            if (!results.decompileCompleted()) continue;

            String code = results.getDecompiledFunction().getC();
            writer.println("═══ " + funcName + " @ " + func.getEntryPoint() + " ═══");
            writer.println(code);
            writer.println();
            apiCount++;

            // Extract URLs from decompiled code
            Matcher urlMatcher = Pattern.compile("https?://[^\\s\"'<>]+").matcher(code);
            while (urlMatcher.find()) {
                urlWriter.println(urlMatcher.group() + " [in " + funcName + "]");
                urlCount++;
            }
        }

        writer.close();
        urlWriter.close();
        decomp.dispose();
        println("API export: " + apiCount + " network functions, " + urlCount + " URLs extracted");
    }
}
