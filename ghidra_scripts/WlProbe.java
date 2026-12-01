// Probe functions related to Workload / stats / queues.
// Scans memory for keyword strings (UTF-16LE and ASCII), reports refs, decompiles
// every function that references them.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.Address;
import ghidra.program.model.mem.Memory;
import ghidra.program.model.mem.MemoryBlock;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.Reference;
import ghidra.program.model.symbol.ReferenceIterator;
import java.io.*;
import java.util.*;

public class WlProbe extends GhidraScript {

    private List<long[]> ranges = new ArrayList<>(); // start, end (exclusive)
    private Map<Long, String> hits = new LinkedHashMap<>();
    private Map<Long, String> hitText = new LinkedHashMap<>();

    private static final String[] KEYWORDS = {
        "Workload Calendar",
        "Error initializing workload window",
        "Error setting up graphic workload",
        "Cannot update workload graph",
        "Error closing Workload",
        "outstanding.dat",
        "itemoutstanding.dat",
        "otopic.dat",
        "topicload.dat",
        "burden",
        "itemburden",
        "topicburden",
        "Item workload",
        "Topic workload",
        "time.tim",
        "Ret.dat",
        "Outstanding topics",
        "Outstanding items",
        "Priority queue",
        "priority.sub",
        "Outstanding.sub",
        "workload"
    };

    private void addHit(long addr, String kw, String text) {
        String key = Long.toHexString(addr);
        if (!hits.containsKey(addr)) {
            hits.put(addr, kw);
            hitText.put(addr, text);
        }
    }

    private void scan(byte[] data, long base) {
        for (String kw : KEYWORDS) {
            // UTF-16LE
            byte[] pat = new byte[kw.length() * 2];
            for (int i = 0; i < kw.length(); i++) {
                pat[i * 2] = (byte) kw.charAt(i);
                pat[i * 2 + 1] = 0;
            }
            int idx = 0;
            while ((idx = indexOf(data, pat, idx)) >= 0) {
                addHit(base + idx, kw, "U16:" + kw);
                idx += 2;
            }
            // ASCII
            byte[] patA = kw.getBytes();
            idx = 0;
            while ((idx = indexOf(data, patA, idx)) >= 0) {
                addHit(base + idx, kw, "A:" + kw);
                idx += 1;
            }
        }
    }

    private static int indexOf(byte[] hay, byte[] needle, int from) {
        outer:
        for (int i = from; i <= hay.length - needle.length; i++) {
            for (int j = 0; j < needle.length; j++) {
                if (hay[i + j] != needle[j]) continue outer;
            }
            return i;
        }
        return -1;
    }

    @Override
    public void run() throws Exception {
        String outPath = "F:\\Projects\\逆向\\work\\wl16\\wl_decomp.txt";
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(outPath)));
        pw.println("=== " + currentProgram.getName() + "  functions=" +
                currentProgram.getFunctionManager().getFunctionCount());

        Memory mem = currentProgram.getMemory();
        for (MemoryBlock b : mem.getBlocks()) {
            if (!b.isInitialized()) continue;
            byte[] data = new byte[(int) b.getSize()];
            b.getBytes(b.getStart(), data);
            scan(data, b.getStart().getOffset());
        }
        pw.println("string hits: " + hits.size());

        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);

        Set<Long> funcs = new LinkedHashSet<>();
        Map<Long, List<String>> fnHits = new HashMap<>();

        List<Long> addrs = new ArrayList<>(hits.keySet());
        Collections.sort(addrs);
        for (long a : addrs) {
            Address addr = toAddr(a);
            pw.println("\n--- 0x" + Long.toHexString(a) + "  " + hitText.get(a));
            ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(addr);
            int n = 0;
            while (it.hasNext()) {
                Reference r = it.next();
                Address from = r.getFromAddress();
                Function f = getFunctionContaining(from);
                pw.println("    ref from " + from + " type=" + r.getReferenceType() +
                        "  in " + (f == null ? "<no function>" : f.getName() + "@" + f.getEntryPoint()));
                if (f != null) {
                    long ep = f.getEntryPoint().getOffset();
                    funcs.add(ep);
                    fnHits.computeIfAbsent(ep, k -> new ArrayList<>()).add(hitText.get(a));
                }
                n++;
            }
            if (n == 0) pw.println("    (no refs)");
        }

        pw.println("\n\n########## DECOMPILED FUNCTIONS: " + funcs.size());
        int cnt = 0;
        for (long ep : funcs) {
            if (cnt++ >= 60) { pw.println("... truncated"); break; }
            Function f = getFunctionAt(toAddr(ep));
            pw.println("\n\n==================================================================");
            pw.println("=== FUN_" + Long.toHexString(ep) + " @ 0x" + Long.toHexString(ep) +
                    " name=" + (f == null ? "?" : f.getName()) +
                    " body=" + (f == null ? "?" : f.getBody().getNumAddresses()));
            pw.println("=== matched: " + fnHits.get(ep));
            pw.println("==================================================================");
            if (f == null) { pw.println("(no function)"); continue; }
            DecompileResults r = d.decompileFunction(f, 200, monitor);
            if (r != null && r.decompileCompleted()) {
                pw.println(r.getDecompiledFunction().getC());
            } else {
                pw.println("decompile failed: " + (r == null ? "null" : r.getErrorMessage()));
            }
        }
        d.dispose();
        pw.close();
        println("wrote " + outPath);
    }
}
