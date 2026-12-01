// Probe 5: find code that reads Topic Proportion / Item Sorting / Topic Sorting.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.Reference;
import ghidra.program.model.symbol.ReferenceIterator;
import java.io.*;
import java.util.*;

public class WlProbe5 extends GhidraScript {

    private long[] KEYVAS = {
        0xa74438L, 0xa816d8L,   // Topic Proportion
        0xa743e8L, 0xa81688L,   // Item Sorting
        0xa74410L, 0xa816b0L,   // Topic Sorting
        0xa73df4L, 0xa81574L    // Outstanding day (file 0x65f374 -> +0x400c00 = 0xa5ff74?) placeholder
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
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(
                "F:\\Projects\\逆向\\work\\wl16\\wl_decomp5.txt")));
        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);

        // locate strings dynamically to avoid VA guesswork
        String[] kws = {"Topic Proportion", "Item Sorting", "Topic Sorting", "Outstanding day"};
        Map<Long, String> hits = new LinkedHashMap<>();
        ghidra.program.model.mem.Memory mem = currentProgram.getMemory();
        for (ghidra.program.model.mem.MemoryBlock b : mem.getBlocks()) {
            if (!b.isInitialized()) continue;
            byte[] data = new byte[(int) b.getSize()];
            b.getBytes(b.getStart(), data);
            long base = b.getStart().getOffset();
            for (String kw : kws) {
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

        Set<Long> funcs = new LinkedHashSet<>();
        for (long a : new ArrayList<>(hits.keySet())) {
            pw.println("--- 0x" + Long.toHexString(a) + " " + hits.get(a));
            for (long probe = a - 24; probe <= a; probe++) {
                ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(toAddr(probe));
                while (it.hasNext()) {
                    Reference r = it.next();
                    Address from = r.getFromAddress();
                    Function f = getFunctionContaining(from);
                    pw.println("    to 0x" + Long.toHexString(probe) + " from " + from +
                            " in " + (f == null ? "<none>" : f.getEntryPoint().toString()));
                    if (f != null) funcs.add(f.getEntryPoint().getOffset());
                }
            }
        }

        pw.println("\n########## FUNCS: " + funcs.size());
        int cnt = 0;
        for (long ep : funcs) {
            if (cnt++ >= 12) break;
            Function f = getFunctionAt(toAddr(ep));
            pw.println("\n\n=========================");
            pw.println("=== FUN_" + Long.toHexString(ep) + " body=" +
                    (f == null ? "?" : f.getBody().getNumAddresses()));
            pw.println("=========================");
            if (f == null) continue;
            DecompileResults r = d.decompileFunction(f, 300, monitor);
            if (r != null && r.decompileCompleted()) pw.println(r.getDecompiledFunction().getC());
        }
        d.dispose();
        pw.close();
        println("done funcs=" + funcs.size());
    }
}
