// Extract Delphi published-method addresses (ptr immediately before len+ShortString name)
// and decompile them.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.mem.*;
import ghidra.app.decompiler.*;

public class GrefMethods extends GhidraScript {
    DecompInterface dec;

    long u32(byte[] b, int i) {
        long v = 0;
        for (int k = 3; k >= 0; k--) v = (v << 8) | (b[i + k] & 0xff);
        return v;
    }

    void handle(String name, int maxOcc) {
        byte[] pat;
        try { pat = name.getBytes("US-ASCII"); } catch (Exception e) { return; }
        Address cur = currentProgram.getMinAddress();
        int occ = 0;
        while (occ < maxOcc) {
            Address hit = currentProgram.getMemory().findBytes(cur, pat, null, true, monitor);
            if (hit == null) break;
            Address ss = hit.add(-1);
            byte lenb = 0;
            try { lenb = currentProgram.getMemory().getByte(ss); } catch (Exception e) {}
            if ((lenb & 0xff) == name.length()) {
                byte[] pre = new byte[4];
                try { currentProgram.getMemory().getBytes(ss.add(-4), pre); } catch (Exception e) {}
                long ptr = u32(pre, 0);
                Address pa = toAddr(ptr);
                String block = "";
                try { block = currentProgram.getMemory().getBlock(pa).getName(); } catch (Exception e) {}
                boolean isCode = false;
                try { isCode = currentProgram.getMemory().getBlock(pa).isExecute(); } catch (Exception e) {}
                println(String.format("METHOD %-24s name@%s  ptr=%08x block=%s code=%s",
                        name, ss, ptr, block, isCode));
                if (isCode) {
                    Function f = getFunctionContaining(pa);
                    println("   function=" + (f == null ? "none" : f.getName() + " @" + f.getEntryPoint()));
                    if (f != null) {
                        DecompileResults res = dec.decompileFunction(f, 90, monitor);
                        if (res != null && res.decompileCompleted()) {
                            String c = res.getDecompiledFunction().getC();
                            if (c != null) {
                                for (String line : c.split("\n")) println("   |" + line);
                            }
                        } else println("   decompile failed");
                    }
                }
                occ++;
            }
            cur = hit.add(1);
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) handle(s, 4);
    }
}
