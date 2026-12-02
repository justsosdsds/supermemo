// Auto-postpone probe #3: disassemble undefined region, decompile helpers.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import ghidra.program.model.mem.*;
import ghidra.app.decompiler.*;

public class ApProbe3 extends GhidraScript {
    DecompInterface dec;

    void decompileAt(long va) {
        Address a = toAddr(va);
        Function f = getFunctionContaining(a);
        println("\n######## DECOMPILE VA " + a + " fn=" + (f == null ? "none" : f.getName() + " @ " + f.getEntryPoint()));
        if (f == null) return;
        DecompileResults res = dec.decompileFunction(f, 240, monitor);
        if (res != null && res.decompileCompleted()) {
            String c = res.getDecompiledFunction().getC();
            if (c != null) for (String l : c.split("\n")) println("|" + l);
        } else println("DECOMP FAIL " + (res == null ? "null" : res.getErrorMessage()));
    }

    void dasm(long lo, long hi) throws Exception {
        println("\n######## DASM " + Long.toHexString(lo) + ".." + Long.toHexString(hi));
        Address a = toAddr(lo);
        Address end = toAddr(hi);
        int n = 0;
        while (a.compareTo(end) < 0 && n < 2000) {
            Instruction i = getInstructionAt(a);
            if (i == null) {
                try { disassemble(a); } catch (Exception e) { println("dis err " + a + " " + e); a = a.add(1); continue; }
                i = getInstructionAt(a);
            }
            if (i == null) { println(a + "  ?? " + String.format("%02x", getByte(a))); a = a.add(1); n++; continue; }
            println(String.format("%s  %-46s -> %s", i.getAddress(), i.toString(), i.getFlowType().toString()));
            a = i.getAddress().add(i.getLength());
            n++;
        }
    }

    void findStr(String s) {
        println("\n######## FIND \"" + s + "\"");
        byte[] u = new byte[s.length() * 2];
        for (int i = 0; i < s.length(); i++) { u[i*2] = (byte) s.charAt(i); u[i*2+1] = (byte)(s.charAt(i) >> 8); }
        Address a = currentProgram.getMinAddress();
        int hits = 0;
        while (a != null && hits < 8) {
            Address r = currentProgram.getMemory().findBytes(a, u, null, true, monitor);
            if (r == null) break;
            println("  UTF16 @ " + r);
            // xrefs may point at the length prefix (r-2) or r
            for (long delta = -4; delta <= 0; delta++) {
                Address t = r.add(delta);
                ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(t);
                while (it.hasNext()) {
                    Reference ref = it.next();
                    Function f = getFunctionContaining(ref.getFromAddress());
                    println("      <- " + ref.getFromAddress() + " (str" + delta + ") in "
                            + (f == null ? "?" : f.getName() + "@" + f.getEntryPoint()));
                }
            }
            hits++;
            a = r.add(1);
        }
        if (hits == 0) println("  (not found)");
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.setOptions(new DecompileOptions());
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) {
            if (s.startsWith("fn:")) decompileAt(Long.decode(s.substring(3)));
            else if (s.startsWith("ins:")) {
                String[] p = s.substring(4).split(":");
                dasm(Long.decode(p[0]), Long.decode(p[1]));
            } else if (s.startsWith("find:")) findStr(s.substring(5));
        }
        dec.dispose();
    }
}
