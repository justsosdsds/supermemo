// Auto-postpone research probe: decompile targets, dump raw constants, xrefs.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import ghidra.program.model.mem.*;
import ghidra.app.decompiler.*;

public class ApProbe extends GhidraScript {
    DecompInterface dec;

    void decompileAt(long va) {
        Address a = toAddr(va);
        Function f = getFunctionContaining(a);
        println("\n######## DECOMPILE VA " + a + " fn=" + (f == null ? "none" : f.getName() + " @ " + f.getEntryPoint()));
        if (f == null) return;
        DecompileResults res = dec.decompileFunction(f, 180, monitor);
        if (res != null && res.decompileCompleted()) {
            String c = res.getDecompiledFunction().getC();
            if (c != null) for (String l : c.split("\n")) println("|" + l);
        } else {
            println("DECOMP FAIL " + (res == null ? "null" : res.getErrorMessage()));
        }
    }

    void raw(long va, int n) {
        Address a = toAddr(va);
        MemoryBlock b = currentProgram.getMemory().getBlock(a);
        println("\n######## RAW " + a + " block=" + (b == null ? "none" : b.getName())
                + " init=" + (b == null ? "?" : b.isInitialized()) + " n=" + n);
        try {
            byte[] d = new byte[n];
            currentProgram.getMemory().getBytes(a, d);
            StringBuilder sb = new StringBuilder();
            for (byte x : d) sb.append(String.format("%02x ", x));
            println("HEX: " + sb);
            if (n >= 4) println("F32@+0 = " + Float.intBitsToFloat((int) getInt(a)));
            if (n >= 8) println("F64@+0 = " + Double.longBitsToDouble(getLong(a)));
            // 10-byte x87 extended: 8 mantissa bytes + 2 exp/sign bytes
            if (n >= 10) {
                java.math.BigInteger m = java.math.BigInteger.valueOf(getLong(a));
                if (m.signum() < 0) m = m.add(java.math.BigInteger.ONE.shiftLeft(64));
                int se = (getShort(a.add(8)) & 0xFFFF);
                int exp = se & 0x7FFF;
                java.math.BigDecimal bd = new java.math.BigDecimal(m, 63);
                double v = bd.doubleValue() * Math.pow(2.0, exp - 16383);
                println(String.format("F80@+0 = %.17g (exp=%d sign=%d)", v, exp, (se >> 15) & 1));
            }
        } catch (Exception e) {
            println("RAW ERR " + e);
        }
    }

    void xrefs(long va) {
        Address a = toAddr(va);
        println("\n######## XREFS to " + a);
        ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(a);
        int n = 0;
        while (it.hasNext() && n < 80) {
            Reference r = it.next();
            Address from = r.getFromAddress();
            Function f = getFunctionContaining(from);
            println("  " + from + " type=" + r.getReferenceType()
                    + " in " + (f == null ? "?" : f.getName() + "@" + f.getEntryPoint()));
            n++;
        }
        if (n == 0) println("  (none)");
    }

    void listFns(long lo, long hi) {
        println("\n######## FNS in [" + Long.toHexString(lo) + "," + Long.toHexString(hi) + ")");
        Address min = toAddr(lo), max = toAddr(hi);
        FunctionIterator it = currentProgram.getFunctionManager().getFunctions(min, true);
        while (it.hasNext()) {
            Function f = it.next();
            if (f.getEntryPoint().getOffset() >= hi) break;
            println(String.format("  %s body=%d params=%d", f.getEntryPoint(), f.getBody().getNumAddresses(),
                    f.getParameterCount()));
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.setOptions(new DecompileOptions());
        dec.openProgram(currentProgram);
        println("IMAGEBASE=" + currentProgram.getImageBase());
        for (String s : getScriptArgs()) {
            if (s.startsWith("fn:")) decompileAt(Long.decode(s.substring(3)));
            else if (s.startsWith("raw:")) {
                String[] p = s.substring(4).split(":");
                raw(Long.decode(p[0]), Integer.decode(p[1]));
            } else if (s.startsWith("xref:")) xrefs(Long.decode(s.substring(5)));
            else if (s.startsWith("list:")) {
                String[] p = s.substring(5).split(":");
                listFns(Long.decode(p[0]), Long.decode(p[1]));
            }
        }
        dec.dispose();
    }
}
