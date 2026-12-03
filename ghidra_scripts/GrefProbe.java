// Find Delphi published-method RTTI for reference APIs and dump their code.
// Usage: analyzeHeadless ... -process <prog> -noanalysis -postScript GrefProbe.java
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.mem.*;
import ghidra.program.model.symbol.*;
import ghidra.app.decompiler.*;
import java.util.*;

public class GrefProbe extends GhidraScript {
    DecompInterface dec;

    byte[] findStr(String s) {
        try {
            return s.getBytes("US-ASCII");
        } catch (Exception e) { return null; }
    }

    void dumpAround(Address a, int before, int after) {
        Address st = a.add(-before);
        byte[] buf = new byte[before + after];
        try {
            currentProgram.getMemory().getBytes(st, buf);
        } catch (Exception e) { println("  read fail " + e); return; }
        for (int i = 0; i < buf.length; i += 16) {
            StringBuilder hex = new StringBuilder();
            StringBuilder asc = new StringBuilder();
            for (int j = 0; j < 16 && i + j < buf.length; j++) {
                int v = buf[i + j] & 0xff;
                hex.append(String.format("%02x ", v));
                asc.append(v >= 32 && v < 127 ? (char) v : '.');
            }
            Address la = st.add(i);
            String note = "";
            long val = 0;
            if (i + 4 <= buf.length) {
                for (int k = 3; k >= 0; k--) val = (val << 8) | (buf[i + k] & 0xff);
                Address va = toAddr(val);
                if (currentProgram.getMemory().contains(va)) {
                    note = "  -> VA " + va;
                    try {
                        String nm = getSymbolAt(va) != null ? getSymbolAt(va).getName() : "";
                        if (!nm.isEmpty()) note += " (" + nm + ")";
                    } catch (Exception e) {}
                }
            }
            println(String.format("%s  %-48s %s%s", la, hex.toString(), asc.toString(), note));
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        String[] targets = {"GetReferenceNo", "SetReferenceNo", "AddReferences", "GetReferences",
                            "MergeReferenceNo", "RegisterReferences", "ReferenceRecord",
                            "TReferenceRegistry", "TReferenceRegistryX", "AddReference"};
        for (String t : targets) {
            byte[] pat = findStr(t);
            println("===== searching string \"" + t + "\" =====");
            Address found = null;
            Address cur = currentProgram.getMinAddress();
            while (true) {
                Address hit = currentProgram.getMemory().findBytes(cur, pat, null, true, monitor);
                if (hit == null) break;
                // require a NUL right after (exact string) and printable before boundary
                found = hit;
                println("  string at " + hit);
                // find data pointers to it
                Set<Address> refs = new HashSet<>();
                for (Reference r : currentProgram.getReferenceManager().getReferencesTo(hit)) {
                    refs.add(r.getFromAddress());
                }
                if (refs.isEmpty()) {
                    println("    (no references)");
                }
                for (Address r : refs) {
                    println("    ref from " + r + "  symbol=" + (getSymbolAt(r) == null ? "" : getSymbolAt(r).getName()));
                    dumpAround(r, 16, 48);
                }
                cur = hit.add(1);
            }
            println("");
        }
        println("===== program info =====");
        println("name=" + currentProgram.getName() + " imageBase=" + currentProgram.getImageBase());
    }
}
