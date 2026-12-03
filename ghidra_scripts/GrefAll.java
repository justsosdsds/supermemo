// Dump ALL instructions of a function (no decompile) to inspect calls/args.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;

public class GrefAll extends GhidraScript {
    void dump(long va) {
        Address a = toAddr(va);
        Function f = getFunctionContaining(a);
        if (f == null) { println("no function for " + a); return; }
        println("\n===== " + f.getName() + " @ " + f.getEntryPoint());
        InstructionIterator it = currentProgram.getListing().getInstructions(f.getBody(), true);
        while (it.hasNext()) {
            Instruction i = it.next();
            println(String.format("%s  %-42s -> %s", i.getAddress(), i.toString(),
                    i.getFlowType().toString()));
        }
    }

    public void run() throws Exception {
        for (String s : getScriptArgs()) dump(Long.decode(s));
    }
}
