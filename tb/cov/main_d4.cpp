// Custom main: Verilator 5.020's auto-generated main never writes coverage.dat.
#include "Vtb_mmu_d4_cov.h"
#include "verilated.h"
#include "verilated_cov.h"
int main(int argc, char** argv) {
  auto* ctx = new VerilatedContext; ctx->commandArgs(argc, argv);
  auto* top = new Vtb_mmu_d4_cov{ctx};
  while (!ctx->gotFinish()) { top->eval(); if (!top->eventsPending()) break; ctx->time(top->nextTimeSlot()); }
  top->final(); ctx->coveragep()->write("coverage.dat"); delete top; delete ctx; return 0;
}
