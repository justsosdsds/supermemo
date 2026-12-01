// Probe functions related to Workload.dat, priority.sub, Outstanding.sub.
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

public class WlProbe2 extends GhidraScript {

    private static final String[] KEYWORDS = {
        "\\info\\workload.dat",
        "Cannot create Workload.dat file",
        "Cannot close Workload.dat",
        "Cannot determine workload for day ",
        "Collecting workload data",
        "Furthest day recorded in Workload.dat is ",
        "Wrong item count on ",
        "Wrong topic count on ",
        "Cannot update workload statistics for day ",
        "Cannot get monthly workload for ",
        "Non-zero burden before last repetition date",
        "\\info\\priority.sub",
        "\\info\\Outstanding.sub",
        "Outstanding.sub",
        "priority.sub",
        "Outstanding topics",
        "Outstanding items",
        "Cannot open file: "
    };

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
        String outPath = "F:\\Projects\\逆向\\work\\wl16\\wl_decomp2.txt";
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(outPath)));
        Memory mem = currentProgram.getMemory();

        Map<Long, String> hits = new LinkedHashMap<>();
        for (MemoryBlock b : mem.getBlocks()) {
            if (!b.isInitialized()) continue;
            byte[] data = new byte[(int) b.getSize()];
            b.getBytes(b.getStart(), data);
            long base = b.getStart().getOffset();
            for (String kw : KEYWORDS) {
                byte[] pat = new byte[kw.length() * 2];
                for (int i = 0; i < kw.length(); i++) {
                    pat[i * 2] = (byte) kw.charAt(i);
                    pat[i * 2 + 1] = 0;
                }
                int idx = 0;
                while ((idx = indexOf(data, pat, idx)) >= 0) {
                    hits.put(base + idx, kw);
                    idx += 2;
                }
            }
        }

        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);

        Set<Long> funcs = new LinkedHashSet<>();
        Map<Long, List<String>> fnHits = new HashMap<>();
        List<Long> addrs = new ArrayList<>(hits.keySet());
        Collections.sort(addrs);
        for (long a : addrs) {
            pw.println("--- 0x" + Long.toHexString(a) + "  " + hits.get(a));
            ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(toAddr(a));
            int n = 0;
            while (it.hasNext()) {
                Reference r = it.next();
                Address from = r.getFromAddress();
                Function f = getFunctionContaining(from);
                pw.println("    ref " + from + " " + r.getReferenceType() +
                        " in " + (f == null ? "<none>" : f.getEntryPoint().toString()));
                if (f != null) {
                    long ep = f.getEntryPoint().getOffset();
                    funcs.add(ep);
                    fnHits.computeIfAbsent(ep, k -> new ArrayList<>()).add(hits.get(a));
                }
                n++;
            }
            if (n == 0) pw.println("    (no refs)");
        }

        pw.println("\n\n########## FUNCS: " + funcs.size());
        int cnt = 0;
        for (long ep : funcs) {
            if (cnt++ >= 40) break;
            Function f = getFunctionAt(toAddr(ep));
            pw.println("\n\n==================================================================");
            pw.println("=== FUN_" + Long.toHexString(ep) + " body=" +
                    (f == null ? "?" : f.getBody().getNumAddresses()) + "  matched=" + fnHits.get(ep));
            pw.println("==================================================================");
            if (f == null) { pw.println("(no function)"); continue; }
            DecompileResults r = d.decompileFunction(f, 240, monitor);
            if (r != null && r.decompileCompleted()) {
                pw.println(r.getDecompiledFunction().getC());
            } else {
                pw.println("decompile failed");
            }
        }
        d.dispose();
        pw.close();
        println("wrote " + outPath + "  hits=" + hits.size() + " funcs=" + funcs.size());
    }
}
