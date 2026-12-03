// Dump Delphi RTTI method-info table around a ShortString name and decode code pointers.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.mem.*;
import ghidra.app.decompiler.*;

public class GrefProbe2 extends GhidraScript {
    DecompInterface dec;

    String fname(Address a) {
        Function f = getFunctionAt(a);
        if (f != null) return f.getName();
        Function c = getFunctionContaining(a);
        if (c != null) return c.getName() + "+";
        return "";
    }

    void dumpRegion(Address base, int len) {
        Memory mem = currentProgram.getMemory();
        byte[] buf = new byte[len];
        try { mem.getBytes(base, buf); } catch (Exception e) { println("read fail " + e); return; }
        for (int i = 0; i + 4 <= len; i += 4) {
            long val = 0;
            for (int k = 3; k >= 0; k--) val = (val << 8) | (buf[i + 3 - k] & 0xff);
            Address p = toAddr(val & 0xffffffffL);
            String note = "";
            MemoryBlock mb = null;
            try { mb = mem.getBlock(p); } catch (Exception e) {}
            if (mb != null) {
                note = "ptr " + p + " in " + mb.getName() + " " + fname(p);
            }
            println(String.format("%s: %08x %08x %08x %08x  | %08x %s",
                    base.add(i),
                    u32(buf, i), i + 4 <= len ? u32(buf, i + 4) : 0,
                    i + 8 <= len ? u32(buf, i + 8) : 0, i + 12 <= len ? u32(buf, i + 12) : 0,
                    val & 0xffffffffL, note));
        }
    }

    static long u32(byte[] b, int i) {
        long v = 0;
        for (int k = 3; k >= 0; k--) v = (v << 8) | (b[i + k] & 0xff);
        return v;
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        String[] targets = {"GetReferenceNo", "SetReferenceNo", "AddReferences", "GetReferences",
                            "MergeReferenceNo", "ReferenceRecord", "TReferenceRegistryX",
                            "RegisterReferences", "ModifyReference", "NewReference"};
        for (String t : targets) {
            byte[] pat;
            try { pat = t.getBytes("US-ASCII"); } catch (Exception e) { continue; }
            Address cur = currentProgram.getMinAddress();
            while (true) {
                Address hit = currentProgram.getMemory().findBytes(cur, pat, null, true, monitor);
                if (hit == null) break;
                // ShortString: length byte just before
                Address ss = hit.add(-1);
                byte lenb = 0;
                try { lenb = currentProgram.getMemory().getByte(ss); } catch (Exception e) {}
                println("=== '" + t + "' @ " + hit + "  prevbyte=" + String.format("%02x", lenb & 0xff)
                        + " (expected " + String.format("%02x", t.length()) + ")");
                if ((lenb & 0xff) == t.length()) {
                    println("  ShortString starts at " + ss + " -> dump -32..+96");
                    dumpRegion(ss.add(-32), 128);
                    // search whole program for pointer to ss
                    byte[] pv = new byte[4];
                    long pval = ss.getOffset();
                    for (int k = 0; k < 4; k++) pv[k] = (byte) ((pval >> (8 * k)) & 0xff);
                    Address c2 = currentProgram.getMinAddress();
                    int found = 0;
                    while (found < 8) {
                        Address ph = currentProgram.getMemory().findBytes(c2, pv, null, true, monitor);
                        if (ph == null) break;
                        println("  pointer-to-shortstring found at " + ph);
                        dumpRegion(ph.add(-24), 56);
                        found++;
                        c2 = ph.add(1);
                    }
                    if (found == 0) println("  (no 4-byte pointer to shortstring)");
                }
                cur = hit.add(1);
            }
        }
    }
}
