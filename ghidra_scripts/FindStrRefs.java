// Find a UTF-16 string in memory, then list all references to its address and
// to nearby addresses (+-16) from the whole program (or the first hit).
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.mem.*;
import ghidra.program.model.symbol.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

public class FindStrRefs extends GhidraScript {
    public void run() throws Exception {
        for (String s : getScriptArgs()) {
            byte[] pat = s.getBytes(StandardCharsets.UTF_16LE);
            Address found = null;
            Memory mem = currentProgram.getMemory();
            int scanned = 0;
            for (MemoryBlock blk : mem.getBlocks()) {
                if (!blk.isInitialized()) continue;
                Address cur = blk.getStart();
                while (cur != null && scanned < 40) {
                    Address a = mem.findBytes(cur, pat, null, true, monitor);
                    if (a == null) break;
                    if (!blk.contains(a)) break;
                    println("FOUND '" + s + "' at " + a + " (" + a.getOffset() + ")");
                    if (found == null) found = a;
                    cur = a.add(1);
                    scanned++;
                }
            }
            if (found == null) { println("NOT FOUND " + s); continue; }
            for (int d = -12; d <= 12; d += 4) {
                Address t = found.add(d);
                println("-- refs to " + t);
                ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(t);
                int n = 0;
                while (it.hasNext()) {
                    Reference r = it.next();
                    Function f = getFunctionContaining(r.getFromAddress());
                    println("   " + r.getFromAddress() + " " + r.getReferenceType()
                            + " func=" + (f == null ? "-" : f.getName() + "@" + f.getEntryPoint()));
                    n++;
                }
                if (n == 0) println("   (none)");
            }
        }
    }
}
