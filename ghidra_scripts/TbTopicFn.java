// Decompile the function containing each given VA, and list callers of it.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import java.util.*;

public class TbTopicFn extends GhidraScript {
    DecompInterface dec;

    @Override
    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) {
            long va = Long.decode(s);
            Address a = toAddr(va);
            println("################ ADDR " + a);
            Function f = getFunctionContaining(a);
            if (f == null) {
                println("  no function contains " + a);
                continue;
            }
            println("  function " + f.getName() + " @ " + f.getEntryPoint()
                    + "  size=" + f.getBody().getNumAddresses());
            // callers
            Set<Address> callers = new TreeSet<>();
            ReferenceIterator refs = currentProgram.getReferenceManager()
                    .getReferencesTo(f.getEntryPoint());
            while (refs.hasNext()) {
                Reference r = refs.next();
                callers.add(r.getFromAddress());
            }
            for (Address c : callers) {
                Function cf = getFunctionContaining(c);
                println("  caller " + c + " in " + (cf == null ? "?" : cf.getName() + "@" + cf.getEntryPoint()));
            }
            DecompileResults res = dec.decompileFunction(f, 240, monitor);
            if (res != null && res.decompileCompleted()) {
                for (String l : res.getDecompiledFunction().getC().split("\n")) {
                    println("|" + l);
                }
            } else {
                println("  decompile failed: " + (res == null ? "null" : res.getErrorMessage()));
            }
        }
    }
}
