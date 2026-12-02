// Auto-postpone probe #2: decompile, disassemble, find strings + xrefs.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import ghidra.program.model.mem.*;
import ghidra.app.decompiler.*;

public class ApProbe2 extends GhidraScript {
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

    void ins(long lo, long hi) {
        println("\n######## INS " + Long.toHexString(lo) + ".." + Long.toHexString(hi));
        Address min = toAddr(lo), max = toAddr(hi);
        InstructionIterator it = currentProgram.getListing().getInstructions(min, true);
        int n = 0;
        while (it.hasNext() && n < 1400) {
            Instruction i = it.next();
            if (i.getAddress().getOffset() >= hi) break;
            println(String.format("%s  %-46s -> %s", i.getAddress(), i.toString(),
                    i.getFlowType().toString()));
            n++;
        }
    }

    void raw(long va, int n) {
        Address a = toAddr(va);
        MemoryBlock b = currentProgram.getMemory().getBlock(a);
        println("\n######## RAW " + a + " block=" + (b == null ? "none" : b.getName()) + " n=" + n);
        try {
            byte[] d = new byte[n];
            currentProgram.getMemory().getBytes(a, d);
            StringBuilder sb = new StringBuilder();
            for (byte x : d) sb.append(String.format("%02x ", x));
            println("HEX: " + sb);
            if (n >= 4) println("F32@+0 = " + Float.intBitsToFloat((int) getInt(a)));
            if (n >= 8) println("F64@+0 = " + Double.longBitsToDouble(getLong(a)));
        } catch (Exception e) { println("RAW ERR " + e); }
    }

    void xrefs(long va) {
        Address a = toAddr(va);
        println("\n######## XREFS to " + a);
        ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(a);
        int n = 0;
        while (it.hasNext() && n < 100) {
            Reference r = it.next();
            Address from = r.getFromAddress();
            Function f = getFunctionContaining(from);
            println("  " + from + " type=" + r.getReferenceType()
                    + " in " + (f == null ? "?" : f.getName() + "@" + f.getEntryPoint()));
            n++;
        }
        if (n == 0) println("  (none)");
    }

    void findStr(String s) {
        println("\n######## FIND \"" + s + "\"");
        // UTF-16LE
        byte[] u = new byte[s.length() * 2];
        for (int i = 0; i < s.length(); i++) {
            u[i * 2] = (byte) s.charAt(i);
            u[i * 2 + 1] = (byte) (s.charAt(i) >> 8);
        }
        Address a = currentProgram.getMinAddress();
        Address end = currentProgram.getMaxAddress();
        int hits = 0;
        while (a != null && hits < 12) {
            Address r = currentProgram.getMemory().findBytes(a, u, null, true, monitor);
            if (r == null) break;
            println("  UTF16 @ " + r + " block=" + currentProgram.getMemory().getBlock(r).getName());
            xrefsToAddr(r);
            hits++;
            a = r.add(1);
            if (a.compareTo(end) > 0) break;
        }
        if (hits == 0) println("  (not found)");
    }

    void xrefsToAddr(Address a) {
        ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(a);
        int n = 0;
        while (it.hasNext()) {
            Reference r = it.next();
            Function f = getFunctionContaining(r.getFromAddress());
            println("      <- " + r.getFromAddress() + " in "
                    + (f == null ? "?" : f.getName() + "@" + f.getEntryPoint()));
            n++;
        }
        if (n == 0) println("      (no direct xref)");
    }

    void listFns(long lo, long hi) {
        println("\n######## FNS in [" + Long.toHexString(lo) + "," + Long.toHexString(hi) + ")");
        Address min = toAddr(lo), max = toAddr(hi);
        FunctionIterator it = currentProgram.getFunctionManager().getFunctions(min, true);
        while (it.hasNext()) {
            Function f = it.next();
            if (f.getEntryPoint().getOffset() >= hi) break;
            println(String.format("  %s body=%d", f.getEntryPoint(), f.getBody().getNumAddresses()));
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.setOptions(new DecompileOptions());
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) {
            if (s.startsWith("fn:")) decompileAt(Long.decode(s.substring(3)));
            else if (s.startsWith("ins:")) {
                String[] p = s.substring(4).split(":");
                ins(Long.decode(p[0]), Long.decode(p[1]));
            } else if (s.startsWith("raw:")) {
                String[] p = s.substring(4).split(":");
                raw(Long.decode(p[0]), Integer.decode(p[1]));
            } else if (s.startsWith("xref:")) xrefs(Long.decode(s.substring(5)));
            else if (s.startsWith("find:")) findStr(s.substring(5));
            else if (s.startsWith("list:")) {
                String[] p = s.substring(5).split(":");
                listFns(Long.decode(p[0]), Long.decode(p[1]));
            }
        }
        dec.dispose();
    }
}
