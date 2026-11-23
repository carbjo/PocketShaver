/*
 *  ppc-cpu.cpp - PowerPC CPU definition
 *
 *  Kheperix (C) 2003-2005 Gwenole Beauchesne
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307  USA
 */

#include "sysdeps.h"
#include <stdlib.h>
#include <stdio.h>
#include <assert.h>
#include "vm_alloc.h"
#include "cpu/vm.hpp"
#include "cpu/ppc/ppc-cpu.hpp"
#ifndef SHEEPSHAVER
#include "basic-kernel.hpp"
#endif

#ifdef SHEEPSHAVER
#include "cpu_emulation.h"  // RAMBase / RAMSize / ROMBase / ROM_SIZE for in_guest_range
#endif

#if PPC_ENABLE_JIT
#include "cpu/jit/dyngen-exec.h"
#endif

#if ENABLE_MON
#include "mon.h"
#include "mon_disass.h"
#endif

#define DEBUG 0
#include "debug.h"

#if PPC_PROFILE_GENERIC_CALLS
uint32 powerpc_cpu::generic_calls_count[PPC_I(MAX)];
static int generic_calls_ids[PPC_I(MAX)];
const int generic_calls_top_ten = 20;

int generic_calls_compare(const void *e1, const void *e2)
{
	const int id1 = *(const int *)e1;
	const int id2 = *(const int *)e2;
	return powerpc_cpu::generic_calls_count[id2] - powerpc_cpu::generic_calls_count[id1];
}
#endif

#if PPC_PROFILE_REGS_USE
int register_info_compare(const void *e1, const void *e2)
{
	const powerpc_cpu::register_info *ri1 = (powerpc_cpu::register_info *)e1;
	const powerpc_cpu::register_info *ri2 = (powerpc_cpu::register_info *)e2;
	return ri2->count - ri1->count;
}
#endif

static int ppc_refcount = 0;

#ifdef DO_CONVENTION_CALL_STATICS
template<> bool nv_mem_fun1_t<void, powerpc_cpu, uint32>::do_convention_call_init_done = false;
template<> int nv_mem_fun1_t<void, powerpc_cpu, uint32>::do_convention_call_pf_offset = 0;
template<> int nv_mem_fun1_t<void, powerpc_cpu, uint32>::do_convention_call_code_len = 0;
#endif

void powerpc_cpu::set_register(int id, any_register const & value)
{
	if (id >= powerpc_registers::GPR(0) && id <= powerpc_registers::GPR(31)) {
		gpr(id - powerpc_registers::GPR_BASE) = value.i;
		return;
	}
	if (id >= powerpc_registers::FPR(0) && id <= powerpc_registers::FPR(31)) {
		fpr(id - powerpc_registers::FPR_BASE) = value.d;
		return;
	}
	switch (id) {
	case powerpc_registers::CR:			cr().set(value.i);		break;
	case powerpc_registers::FPSCR:		fpscr() = value.i;		break;
	case powerpc_registers::XER:		xer().set(value.i);		break;
	case powerpc_registers::LR:			lr() = value.i;			break;
	case powerpc_registers::CTR:		ctr() = value.i;		break;
	case basic_registers::PC:
	case powerpc_registers::PC:			pc() = value.i;			break;
	case basic_registers::SP:
	case powerpc_registers::SP:			gpr(1)= value.i;		break;
	default:							abort();				break;
	}
}
any_register powerpc_cpu::get_register(int id)
{
	any_register value;
	if (id >= powerpc_registers::GPR(0) && id <= powerpc_registers::GPR(31)) {
		value.i = gpr(id - powerpc_registers::GPR_BASE);
		return value;
	}
	if (id >= powerpc_registers::FPR(0) && id <= powerpc_registers::FPR(31)) {
		value.d = fpr(id - powerpc_registers::FPR_BASE);
		return value;
	}
	switch (id) {
	case powerpc_registers::CR:			value.i = cr().get();	break;
	case powerpc_registers::FPSCR:		value.i = fpscr();		break;
	case powerpc_registers::XER:		value.i = xer().get();	break;
	case powerpc_registers::LR:			value.i = lr();			break;
	case powerpc_registers::CTR:		value.i = ctr();		break;
	case basic_registers::PC:
	case powerpc_registers::PC:			value.i = pc();			break;
	case basic_registers::SP:
	case powerpc_registers::SP:			value.i = gpr(1);		break;
	default:							abort();				break;
	}
	return value;
}

#if KPX_MAX_CPUS != 1
uint32 powerpc_registers::reserve_valid = 0;
uint32 powerpc_registers::reserve_addr = 0;
uint32 powerpc_registers::reserve_data = 0;
#endif

void powerpc_cpu::init_registers()
{
	assert((((uintptr)&vr(0)) % 16) == 0);
	for (int i = 0; i < 32; i++) {
		gpr(i) = 0;
		fpr(i) = 0;
	}
	cr().set(0);
	fpscr() = 0;
	xer().set(0);
	lr() = 0;
	ctr() = 0;
	// 6xx/7xx reset starts in real mode with high exception vectors selected;
	// the ROM establishes EE/IR/DR and the remaining execution state itself.
	// Using the old fabricated mfmsr value here would enable DEC during the
	// nanokernel's boot-time decrementer calibration.
	msr() = 0x00000040;
	srr0() = 0;
	srr1() = 0;
	for (int i = 0; i < 4; i++)
		sprg(i) = 0;
	for (int i = 0; i < 16; i++)
		sr(i) = 0;
	decrementer_base = 0xffffffffu;
	decrementer_base_ticks = 0;
	decrementer_next_underflow = ~(uint64)0;
	decrementer_pending = false;
	decrementer_initialized = false;
	decrementer_last_write = 0;
	decrementer_minimum_write = 0xffffffffu;
	decrementer_maximum_write = 0;
	decrementer_write_count = 0;
	decrementer_delivery_count = 0;
#ifdef SHEEPSHAVER
	decrementer_timer = NULL;
	decrementer_timer_deadline = ~(uint64)0;
	decrementer_timer_stop = false;
#endif
	pc() = 0;
}

void powerpc_cpu::ResetRegisters(void)
{
#ifdef SHEEPSHAVER
	stop_decrementer_timer();
#endif
	init_registers();
}

void powerpc_cpu::init_flight_recorder()
{
#if PPC_FLIGHT_RECORDER
	log_ptr = 0;
	log_ptr_wrapped = false;
#endif
}

void powerpc_cpu::do_record_step(uint32 pc, uint32 opcode)
{
#if PPC_FLIGHT_RECORDER
	log[log_ptr].pc = pc;
	log[log_ptr].opcode = opcode;
#ifdef SHEEPSHAVER
	log[log_ptr].sp = gpr(1);
	log[log_ptr].r24 = gpr(24);
#endif
#if PPC_FLIGHT_RECORDER >= 2
	for (int i = 0; i < 32; i++) {
		log[log_ptr].r[i] = gpr(i);
		log[log_ptr].fr[i] = fpr(i);
	}
	log[log_ptr].lr = lr();
	log[log_ptr].ctr = ctr();
	log[log_ptr].cr = cr().get();
	log[log_ptr].xer = xer().get();
	log[log_ptr].fpscr = fpscr();
#endif
	log_ptr++;
	if (log_ptr == LOG_SIZE) {
		log_ptr = 0;
		log_ptr_wrapped = true;
	}
#endif
}

#if PPC_FLIGHT_RECORDER
void powerpc_cpu::start_log()
{
	logging = true;
	invalidate_cache();
}

void powerpc_cpu::stop_log()
{
	logging = false;
	invalidate_cache();
}

void powerpc_cpu::dump_log(const char *filename)
{
	if (filename == NULL)
		filename = "ppc.log";

	FILE *f = fopen(filename, "w");
	if (f == NULL)
		return;

	int start_ptr = 0;
	int log_size = log_ptr;
	if (log_ptr_wrapped) {
		start_ptr = log_ptr;
		log_size = LOG_SIZE;
	}

	for (int i = 0; i < log_size; i++) {
		int j = (i + start_ptr) % LOG_SIZE;
#if PPC_FLIGHT_RECORDER >= 2
		fprintf(f, " pc %08x  lr %08x ctr %08x  cr %08x xer %08x ", log[j].pc, log[j].lr, log[j].ctr, log[j].cr, log[j].xer);
		fprintf(f, " r0 %08x  r1 %08x  r2 %08x  r3 %08x ", log[j].r[0], log[j].r[1], log[j].r[2], log[j].r[3]);
		fprintf(f, " r4 %08x  r5 %08x  r6 %08x  r7 %08x ", log[j].r[4], log[j].r[5], log[j].r[6], log[j].r[7]);
		fprintf(f, " r8 %08x  r9 %08x r10 %08x r11 %08x ", log[j].r[8], log[j].r[9], log[j].r[10], log[j].r[11]);
		fprintf(f, "r12 %08x r13 %08x r14 %08x r15 %08x ", log[j].r[12], log[j].r[13], log[j].r[14], log[j].r[15]);
		fprintf(f, "r16 %08x r17 %08x r18 %08x r19 %08x ", log[j].r[16], log[j].r[17], log[j].r[18], log[j].r[19]);
		fprintf(f, "r20 %08x r21 %08x r22 %08x r23 %08x ", log[j].r[20], log[j].r[21], log[j].r[22], log[j].r[23]);
		fprintf(f, "r24 %08x r25 %08x r26 %08x r27 %08x ", log[j].r[24], log[j].r[25], log[j].r[26], log[j].r[27]);
		fprintf(f, "r28 %08x r29 %08x r30 %08x r31 %08x\n", log[j].r[28], log[j].r[29], log[j].r[30], log[j].r[31]);
		fprintf(f, "opcode %08x\n", log[j].opcode);
#else
		fprintf(f, " pc %08x opc %08x", log[j].pc, log[j].opcode);
#ifdef SHEEPSHAVER
		fprintf(f, " sp %08x r24 %08x", log[j].sp, log[j].r24);
#endif
		fprintf(f, "| ");
#if !ENABLE_MON
		fprintf(f, "\n");
#endif
#endif
#if ENABLE_MON
		disass_ppc(f, log[j].pc, log[j].opcode);
#endif
	}
	fclose(f);
}
#endif

#if ENABLE_MON
static uint32 mon_read_byte_ppc(uintptr addr)
{
	return *((uint8 *)addr);
}

static void mon_write_byte_ppc(uintptr addr, uint32 b)
{
	uint8 *m = (uint8 *)addr;
	*m = b;
}
#endif

void powerpc_cpu::initialize()
{
#ifdef SHEEPSHAVER
	printf("PowerPC CPU emulator by Gwenole Beauchesne\n");
#endif

#if PPC_PROFILE_REGS_USE
	reginfo = new register_info[32];
	for (int i = 0; i < 32; i++) {
		reginfo[i].id = i;
		reginfo[i].count = 0;
	}
#endif

	init_flight_recorder();
	init_decoder();
	init_registers();
	init_decode_cache();
	execute_depth = 0;
	processing_interrupt = false;

	// Initialize block lookup table
#if PPC_DECODE_CACHE || PPC_ENABLE_JIT
	my_block_cache.initialize();
#endif

	// Init cache range invalidate recorder
	cache_range.start = cache_range.end = 0;

#if PPC_ENABLE_JIT && DYNGEN_DIRECT_BLOCK_CHAINING
	cache_generation = 0;
#endif

	// Init syscalls handler
	execute_do_syscall = NULL;

	// Init field2mask
	for (int i = 0; i < 256; i++) {
		uint32 mask = 0;
		if (i & 0x01) mask |= 0x0000000f;
		if (i & 0x02) mask |= 0x000000f0;
		if (i & 0x04) mask |= 0x00000f00;
		if (i & 0x08) mask |= 0x0000f000;
		if (i & 0x10) mask |= 0x000f0000;
		if (i & 0x20) mask |= 0x00f00000;
		if (i & 0x40) mask |= 0x0f000000;
		if (i & 0x80) mask |= 0xf0000000;
		field2mask[i] = mask;
	}

#if ENABLE_MON
	mon_init();
	mon_read_byte = mon_read_byte_ppc;
	mon_write_byte = mon_write_byte_ppc;
#endif

#if PPC_PROFILE_COMPILE_TIME
	compile_count = 0;
	compile_time = 0;
	emul_start_time = clock();
#endif
}

#if PPC_ENABLE_JIT
void powerpc_cpu::enable_jit(uint32 cache_size)
{
	if (cache_size)
		codegen.set_cache_size(cache_size);
	// A failed initialize (e.g. MAP_JIT refused without the allow-jit
	// entitlement) must leave the interpreter tiers in charge
	use_jit = codegen.initialize();
}

uint8 *powerpc_cpu::jit_exec_return_addr()
{
	return codegen.exec_return_addr();
}

void *powerpc_cpu::jit_jump_next(powerpc_block_info *bi)
{
	const uint32 npc = pc();
	if (bi->pc != npc && (bi = my_block_cache.fast_find(npc)) == NULL)
		return NULL;
	return bi->entry_point;
}

extern "C" void *kpx_jit_jump_next(void *cpu, void *bi)
{
	return ((powerpc_cpu *)cpu)->jit_jump_next((powerpc_block_info *)bi);
}

// Variant for the x86 dyngen dispatch: never returns NULL, so generated
// code can jump through the result unconditionally — a lookup miss leaves
// execute() via the exec-return glue instead.
extern "C" void *kpx_jit_jump_next_or_exit(void *cpu, void *bi)
{
	powerpc_cpu *the_cpu = (powerpc_cpu *)cpu;
	void *entry = the_cpu->jit_jump_next((powerpc_block_info *)bi);
	return entry ? entry : (void *)the_cpu->jit_exec_return_addr();
}

extern "C" unsigned long kpx_jit_pc_offset(void *cpu)
{
	return ((powerpc_cpu *)cpu)->jit_pc_offset();
}

extern "C" unsigned long kpx_jit_spcflags_offset(void *cpu)
{
	return ((powerpc_cpu *)cpu)->jit_spcflags_offset();
}
extern "C" unsigned long kpx_jit_gpr_offset(void *cpu, int i)
{
	return ((powerpc_cpu *)cpu)->jit_gpr_offset(i);
}
extern "C" unsigned long kpx_jit_cr_offset(void *cpu)
{
	return ((powerpc_cpu *)cpu)->jit_cr_offset();
}
extern "C" unsigned long kpx_jit_xer_offset(void *cpu)
{
	return ((powerpc_cpu *)cpu)->jit_xer_offset();
}
extern "C" unsigned long kpx_jit_lr_offset(void *cpu)
{
	return ((powerpc_cpu *)cpu)->jit_lr_offset();
}
extern "C" unsigned long kpx_jit_ctr_offset(void *cpu)
{
	return ((powerpc_cpu *)cpu)->jit_ctr_offset();
}
extern "C" unsigned long kpx_jit_vrsave_offset(void *cpu)
{
	return ((powerpc_cpu *)cpu)->jit_vrsave_offset();
}
extern "C" unsigned long kpx_jit_fpr_offset(void *cpu, int i)
{
	return ((powerpc_cpu *)cpu)->jit_fpr_offset(i);
}
extern "C" unsigned long kpx_jit_fpscr_offset(void *cpu)
{
	return ((powerpc_cpu *)cpu)->jit_fpscr_offset();
}
extern "C" unsigned long kpx_jit_vr_offset(void *cpu, int i)
{
	return ((powerpc_cpu *)cpu)->jit_vr_offset(i);
}
#endif

// Memory allocator returning powerpc_cpu objects aligned on 16-byte boundaries
// FORMAT: [ alignment ] magic identifier, offset to malloc'ed data, powerpc_cpu data
void *powerpc_cpu::operator new(size_t size)
{
	const int ALIGN = 16;

	// Allocate enough space for powerpc_cpu data + signature + align pad
	uint8 *ptr = (uint8 *)malloc(size + ALIGN * 2);
	if (ptr == NULL)
		throw std::bad_alloc();

	// Align memory
	int ofs = 0;
	while ((((uintptr)ptr) % ALIGN) != 0)
		ofs++, ptr++;

	// Insert signature and offset
	struct aligned_block_t {
		uint32 pad[(ALIGN - 8) / 4];
		uint32 signature;
		uint32 offset;
		uint8  data[sizeof(powerpc_cpu)];
	};
	aligned_block_t *blk = (aligned_block_t *)ptr;
	blk->signature = 0x53435055;		/* 'SCPU' */
	blk->offset = ofs + (&blk->data[0] - (uint8 *)blk);
	assert((((uintptr)&blk->data) % ALIGN) == 0);
	return &blk->data[0];
}

void powerpc_cpu::operator delete(void *p)
{
	uint32 *blk = (uint32 *)p;
	assert(blk[-2] == 0x53435055);		/* 'SCPU' */
	void *ptr = (void *)(((uintptr)p) - blk[-1]);
	free(ptr);
}

#ifdef SHEEPSHAVER
powerpc_cpu::powerpc_cpu()
#if PPC_ENABLE_JIT
	: codegen(this)
#endif
#else
powerpc_cpu::powerpc_cpu(task_struct *parent_task)
	: basic_cpu(parent_task)
#if PPC_ENABLE_JIT
	, codegen(this)
#endif
#endif
{
#if PPC_ENABLE_JIT
	use_jit = false;
#endif
	spcflags().init();
	++ppc_refcount;
	initialize();
}

powerpc_cpu::~powerpc_cpu()
{
#ifdef SHEEPSHAVER
	stop_decrementer_timer();
#endif
	--ppc_refcount;
#if PPC_PROFILE_COMPILE_TIME
	clock_t emul_end_time = clock();

	const char *type = NULL;
#if PPC_ENABLE_JIT
	if (use_jit)
		type = "compile";
#endif
#if PPC_DECODE_CACHE
	if (!type)
		type = "predecode";
#endif
	if (type) {
		printf("### Statistics for block %s\n", type);
		printf("Total block %s count : %d\n", type, compile_count);
		uint32 emul_time = emul_end_time - emul_start_time;
		printf("Total emulation time : %.1f sec\n",
			   double(emul_time) / double(CLOCKS_PER_SEC));
		printf("Total %s time : %.1f sec (%.1f%%)\n", type,
			   double(compile_time) / double(CLOCKS_PER_SEC),
			   100.0 * double(compile_time) / double(emul_time));
		printf("\n");
	}
#endif

#if PPC_PROFILE_GENERIC_CALLS
	if (use_jit && ppc_refcount == 0) {
		uint64 total_generic_calls_count = 0;
		for (int i = 0; i < PPC_I(MAX); i++) {
			generic_calls_ids[i] = i;
			total_generic_calls_count += generic_calls_count[i];
		}
		qsort(generic_calls_ids, PPC_I(MAX), sizeof(int), generic_calls_compare);
		printf("Rank      Count Ratio Name\n");
		for (int i = 0; i < generic_calls_top_ten; i++) {
			uint32 mnemo = generic_calls_ids[i];
			uint32 count = generic_calls_count[mnemo];
			const instr_info_t *ii = powerpc_ii_table;
			while (ii->mnemo != mnemo)
				ii++;
			printf("%03d: %10lu %2.1f%% %s\n", i, count, 100.0*double(count)/double(total_generic_calls_count), ii->name);
		}
	}
#endif

#if PPC_PROFILE_REGS_USE
	printf("\n### Statistics for register usage\n");
	uint64 tot_reg_count = 0;
	for (int i = 0; i < 32; i++)
		tot_reg_count += reginfo[i].count;
	qsort(reginfo, 32, sizeof(register_info), register_info_compare);
	uint64 cum_reg_count = 0;
	for (int i = 0; i < 32; i++) {
		cum_reg_count += reginfo[i].count;
	    printf("r%-2d : %16llu %2.1f%% [%3.1f%%]\n",
			   reginfo[i].id, reginfo[i].count,
			   100.0*double(reginfo[i].count)/double(tot_reg_count),
			   100.0*double(cum_reg_count)/double(tot_reg_count));
	}
	delete[] reginfo;
#endif

	kill_decode_cache();

#if ENABLE_MON
	mon_exit();
#endif
}

void powerpc_cpu::dump_registers()
{
	bug(" r0 %08x   r1 %08x   r2 %08x   r3 %08x\n", gpr(0), gpr(1), gpr(2), gpr(3));
	bug(" r4 %08x   r5 %08x   r6 %08x   r7 %08x\n", gpr(4), gpr(5), gpr(6), gpr(7));
	bug(" r8 %08x   r9 %08x  r10 %08x  r11 %08x\n", gpr(8), gpr(9), gpr(10), gpr(11));
	bug("r12 %08x  r13 %08x  r14 %08x  r15 %08x\n", gpr(12), gpr(13), gpr(14), gpr(15));
	bug("r16 %08x  r17 %08x  r18 %08x  r19 %08x\n", gpr(16), gpr(17), gpr(18), gpr(19));
	bug("r20 %08x  r21 %08x  r22 %08x  r23 %08x\n", gpr(20), gpr(21), gpr(22), gpr(23));
	bug("r24 %08x  r25 %08x  r26 %08x  r27 %08x\n", gpr(24), gpr(25), gpr(26), gpr(27));
	bug("r28 %08x  r29 %08x  r30 %08x  r31 %08x\n", gpr(28), gpr(29), gpr(30), gpr(31));
	bug(" f0 %02.5f   f1 %02.5f   f2 %02.5f   f3 %02.5f\n", fpr(0), fpr(1), fpr(2), fpr(3));
	bug(" f4 %02.5f   f5 %02.5f   f6 %02.5f   f7 %02.5f\n", fpr(4), fpr(5), fpr(6), fpr(7));
	bug(" f8 %02.5f   f9 %02.5f  f10 %02.5f  f11 %02.5f\n", fpr(8), fpr(9), fpr(10), fpr(11));
	bug("f12 %02.5f  f13 %02.5f  f14 %02.5f  f15 %02.5f\n", fpr(12), fpr(13), fpr(14), fpr(15));
	bug("f16 %02.5f  f17 %02.5f  f18 %02.5f  f19 %02.5f\n", fpr(16), fpr(17), fpr(18), fpr(19));
	bug("f20 %02.5f  f21 %02.5f  f22 %02.5f  f23 %02.5f\n", fpr(20), fpr(21), fpr(22), fpr(23));
	bug("f24 %02.5f  f25 %02.5f  f26 %02.5f  f27 %02.5f\n", fpr(24), fpr(25), fpr(26), fpr(27));
	bug("f28 %02.5f  f29 %02.5f  f30 %02.5f  f31 %02.5f\n", fpr(28), fpr(29), fpr(30), fpr(31));
	bug(" lr %08x  ctr %08x   cr %08x  xer %08x\n", lr(), ctr(), cr().get(), xer().get());
	bug(" pc %08x fpscr %08x\n", pc(), fpscr());
}

void powerpc_cpu::dump_instruction(uint32 opcode)
{
	bug("[%08x]-> %08x\n", pc(), opcode);
}

void powerpc_cpu::fake_dump_registers(uint32)
{
	dump_registers();
}

void powerpc_registers::interrupt_copy(powerpc_registers &oregs, powerpc_registers const &iregs)
{
	for (int i = 0; i < 32; i++) {
		oregs.gpr[i] = iregs.gpr[i];
		oregs.fpr[i] = iregs.fpr[i];
	}
	oregs.cr	= iregs.cr;
	oregs.fpscr	= iregs.fpscr;
	oregs.xer	= iregs.xer;
	oregs.lr	= iregs.lr;
	oregs.ctr	= iregs.ctr;
	oregs.pc	= iregs.pc;

	uint32 vrsave = iregs.vrsave;
	oregs.vrsave  = vrsave;
	if (vrsave) {
		for (int i = 31; i >= 0; i--) {
			if (vrsave & 1)
				oregs.vr[i] = iregs.vr[i];
			vrsave >>= 1;
		}
	}
}

#ifdef USE_SFL
extern void SflEmulatorPump(void);
#endif
#ifdef SHEEPSHAVER
bool powerpc_cpu::external_interrupt()
{
	// Execute68k and the emulated-opcode bridge still use SheepShaver's legacy
	// callback contract: give it a temporary register file and do not let the
	// nested helper's privileged-register changes escape into the interrupted
	// CPU context.
	powerpc_registers r;
	const system_registers_t saved_system_registers = system_registers;
	powerpc_registers::interrupt_copy(r, regs());
	const bool accepted = HandleInterrupt(&r);
	powerpc_registers::interrupt_copy(regs(), r);
	system_registers = saved_system_registers;
	return accepted;
}
#endif

bool powerpc_cpu::check_spcflags()
{
	if (spcflags().test(SPCFLAG_CPU_EXEC_RETURN | SPCFLAG_CPU_STOP)) {
		spcflags().clear(SPCFLAG_CPU_EXEC_RETURN);
		return false;
	}
#ifdef SHEEPSHAVER
	// Convert a cross-thread assertion into the CPU-side pending level before
	// arbitration. There is no reason to defer this by an extra basic block.
	if (spcflags().test(SPCFLAG_CPU_TRIGGER_INTERRUPT)) {
		spcflags().clear(SPCFLAG_CPU_TRIGGER_INTERRUPT);
		spcflags().set(SPCFLAG_CPU_HANDLE_INTERRUPT);
#ifdef USE_SFL
		SflEmulatorPump();
#endif
	}
	if (spcflags().test(SPCFLAG_CPU_HANDLE_INTERRUPT)) {
		// External exceptions are recognized only while MSR[EE] is set.
		// execute_depth is host recursion, not a guest interrupt mask: the 68K
		// emulator and EMUL_OP bridges deliberately run guest code in nested
		// execute() calls and must retain their established interrupt paths.
		// The SheepShaver override alone rejects a native hardware-vector entry
		// from a nested host frame, where a context switch cannot safely escape.
		if (!processing_interrupt && (msr() & 0x00008000) != 0) {
			// Consume before calling out so an assertion racing with the handler
			// remains visible. A handler which cannot accept this boundary
			// reasserts the level below.
			spcflags().clear(SPCFLAG_CPU_HANDLE_INTERRUPT);
			processing_interrupt = true;
			const bool accepted = external_interrupt();
			processing_interrupt = false;
			if (!accepted)
				spcflags().set(SPCFLAG_CPU_HANDLE_INTERRUPT);
		}
	}
#endif
#ifdef SHEEPSHAVER
	// One read and a compare unless the Event Manager queue actually moved.
	watch_event_queue();
#endif
#if PPC_NATIVE_JIT
	if (spcflags().test(SPCFLAG_JIT_SWITCH) && execute_depth == 1) {
		spcflags().clear(SPCFLAG_JIT_SWITCH);
		invalidate_cache();
	}
#endif
	if (spcflags().test(SPCFLAG_CPU_DECREMENTER))
		spcflags().clear(SPCFLAG_CPU_DECREMENTER);
#if defined(CLASSICSMP) && CLASSICSMP
	if (spcflags().test(SPCFLAG_CPU_IDLE))
		IdleWait();
#endif
	// Host wakeups (notably the 60 Hz tick) also provide a bounded polling
	// point for DEC while translated code is running. Normal nanokernel context
	// returns and writes to DEC service it immediately in ppc-execute.cpp.
	service_decrementer();
	if (spcflags().test(SPCFLAG_CPU_ENTER_MON)) {
		spcflags().clear(SPCFLAG_CPU_ENTER_MON);
#if ENABLE_MON
		// Start up mon in real-mode
		const char *arg[] = {
			"mon",
#ifdef SHEEPSHAVER
			"-m",
#endif
			"-r",
			NULL
		};
		mon(sizeof(arg)/sizeof(arg[0]) - 1, arg);
#endif
	}
	return true;
}

#if PPC_ENABLE_JIT
// Translation-cache churn counters, reported and reset with each full
// flush (note_translation_cache_flush in ppc-translate.cpp)
unsigned long kpx_jit_range_invalidations;		// invalidate_cache_range calls
unsigned long kpx_jit_range_blocks_removed;		// blocks those calls dropped
unsigned long kpx_jit_exec_return_reuses;		// exec-returns resuming a cached block
#endif

#if DYNGEN_DIRECT_BLOCK_CHAINING
void * powerpc_cpu::call_compile_chain_block(powerpc_cpu * the_cpu, block_info *sbi)
{
	return the_cpu->compile_chain_block(sbi);
}

void * PF_CONVENTION powerpc_cpu::compile_chain_block(block_info *sbi)
{
#ifdef KPX_JIT_INSTRUMENT
	// Differential-harness hook (not defined in shipping builds)
	extern unsigned long kpx_jit_chain_count;
	kpx_jit_chain_count++;
#endif

	// Block index is stuffed into the source basic block pointer,
	// which is aligned at least on 4-byte boundaries
	const int n = ((uintptr)sbi) & 3;
	sbi = (block_info *)(((uintptr)sbi) & ~3L);

	const uint32 tpc = sbi->li[n].jmp_pc;
	const uint32 generation = cache_generation;
	block_info *tbi = my_block_cache.find(tpc);
	if (tbi == NULL)
		tbi = compile_block(tpc);
	assert(tbi && tbi->pc == tpc);

	// If compile_block flushed the whole cache on the way, sbi (and its
	// chain slot) no longer exist -- entering tbi unpatched is fine, the
	// driver unwinds at its prologue via SPCFLAG_JIT_EXEC_RETURN
	if (cache_generation != generation)
		return tbi->entry_point;

	dg_set_jmp_target(sbi->li[n].jmp_addr, tbi->entry_point);

	// Register the resolved link with the target so its invalidation can
	// unchain us (cross-page sources are not covered by page-granular
	// range invalidation) -- dep[] slots mirror li[] slots by index
	sbi->remove_dep(&sbi->dep[n]);
	sbi->create_jmpdep(tbi, n);

	return tbi->entry_point;
}
#endif

#define PPC_MSR_FLOAT 0x2000u

bool powerpc_cpu::is_float_instruction(uint32 opcode)
{
	const uint32 primary = opcode >> 26;
	uint32 extended;
	if (primary >= 48 && primary <= 55)
		return true;
	if (primary == 59 || primary == 63)
		return true;
	if (primary != 31)
		return false;
	extended = (opcode >> 1) & 0x3ff;
	return extended == 535 || extended == 567 || extended == 599 || extended == 631 || extended == 663 ||
		extended == 695 || extended == 727 || extended == 759 || extended == 983;
}

void powerpc_cpu::step_fp_block()
{
	for (;;) {
		const uint32 opcode = vm_read_memory_4(pc());
		const instr_info_t *ii = decode(opcode);
		if (!(msr() & PPC_MSR_FLOAT) && is_float_instruction(opcode) && fp_unavailable_eligible() && deliver_fp_unavailable())
			return;
		ii->execute(this, opcode);
		if (instruction_ends_dispatch_block(ii, opcode))
			return;
	}
}

void powerpc_cpu::execute(uint32 entry)
{
	bool invalidated_cache = false;
	pc() = entry;
#if PPC_EXECUTE_DUMP_STATE
	const bool dump_state = true;
#endif
	execute_depth++;
#if PPC_DECODE_CACHE || PPC_ENABLE_JIT
#if PPC_ENABLE_JIT && PPC_REENTRANT_JIT
	// Reentrant JIT: nested execute() may use the block engines only when
	// the JIT is actually active; with jit off, nested calls must keep the
	// pure-interpreter tier exactly as in JIT-less builds
	if (execute_depth == 1 || use_jit) {
#else
	if (execute_depth == 1 || (PPC_ENABLE_JIT && PPC_REENTRANT_JIT)) {
#endif
#if PPC_ENABLE_JIT
		if (use_jit) {
			block_info *bi = my_block_cache.find(pc());
			if (bi == NULL)
				bi = compile_block(pc());
			for (;;) {
				bool exec_returned = false;
				// Execute all cached blocks
				for (;;) {
					codegen.execute(bi->entry_point);

					if (!spcflags().empty()) {
						if (!check_spcflags())
							goto return_site;

						// Force redecoding if cache was invalidated
						if (spcflags().test(SPCFLAG_JIT_EXEC_RETURN)) {
							spcflags().clear(SPCFLAG_JIT_EXEC_RETURN);
							invalidated_cache = true;
							exec_returned = true;
							break;
						}
					}

					// Don't check for backward branches here as this
					// is now done by generated code. Besides, we will
					// get here if the fast cache lookup failed too.
					if ((bi = my_block_cache.find(pc())) == NULL)
						break;
				}

				// Compile new block. An exec-return (a range invalidation
				// from icbi/isync or MakeDataExecutable, trap unwinding)
				// may leave pc()'s block cached: invalidated blocks are
				// already gone from the cache, so reuse a surviving one
				// rather than translate a duplicate that occupies cache
				// space until the next full flush
				if (exec_returned && (bi = my_block_cache.find(pc())) != NULL)
					kpx_jit_exec_return_reuses++;
				else
					bi = compile_block(pc());
			}
		}
#endif
#if PPC_DECODE_CACHE
		block_info *bi = my_block_cache.find(pc());
		if (bi != NULL)
			goto pdi_execute;
		for (;;) {
#if PPC_PROFILE_COMPILE_TIME
			compile_count++;
			clock_t start_time;
			start_time = clock();
#endif
#if PPC_NATIVE_JIT
			if (nativejit && nativejit->mFull)
				invalidate_cache();
#endif
			bi = my_block_cache.new_blockinfo();
			bi->init(pc());

			// Predecode a new block
			block_info::decode_info *di;
			const instr_info_t *ii;
			uint32 opcode;
			uint32 dpc;
			di = bi->di = decode_cache_p;
			dpc = pc() - 4;
			do {
				opcode = vm_read_memory_4(dpc += 4);
				ii = decode(opcode);
#if PPC_EXECUTE_DUMP_STATE
				if (dump_state) {
					di->opcode = opcode;
					di->execute = nv_mem_fun(&powerpc_cpu::dump_instruction);
					di++;
				}
#endif
#if PPC_FLIGHT_RECORDER
				if (is_logging()) {
					di->opcode = opcode;
					di->execute = nv_mem_fun(&powerpc_cpu::record_step);
					di++;
				}
#endif
				di->opcode = opcode;
				di->execute = ii->execute;
				di++;
				if (is_float_instruction(opcode))
					bi->usesfp = true;
#if PPC_EXECUTE_DUMP_STATE
				if (dump_state) {
					di->opcode = 0;
					di->execute = nv_mem_fun(&powerpc_cpu::fake_dump_registers);
					di++;
				}
#endif
				if (di >= decode_cache_end_p) {
					// Invalidate cache and move current code to start
					invalidate_cache();
					const int blocklen = di - bi->di;
					memmove(decode_cache_p, bi->di, blocklen * sizeof(*di));
					bi->di = decode_cache_p;
					di = bi->di + blocklen;
				}
			} while (!instruction_ends_dispatch_block(ii, opcode));
			bi->end_pc = dpc;
			// min_pc is the block's own start (bi->pc), not the execute() entry:
			// a block predecoded below the entry PC would get min_pc > max_pc, and
			// clear_range would miss it on self-modifying code. The JIT translate
			// path likewise uses the block's entry_point.
			bi->min_pc = bi->pc;
			bi->max_pc = dpc;
			bi->size = di - bi->di;
			my_block_cache.add_to_cl_list(bi);
			my_block_cache.add_to_active_list(bi);
			decode_cache_p += bi->size;
#if PPC_NATIVE_JIT
			if (nativejit && !nativejitpaused) {
				bi->nativeentry = NativeJitCompileBlock(bi);
				if (bi->nativeentry)
					decode_cache_p -= bi->size;
			}
#endif
#if PPC_PROFILE_COMPILE_TIME
			compile_time += (clock() - start_time);
#endif

			// Execute all cached blocks
		  pdi_execute:
			for (;;) {
				if (bi->usesfp && !(msr() & PPC_MSR_FLOAT))
					step_fp_block();
				else
#if PPC_NATIVE_JIT
				if (bi->nativeentry) {
#if PPC_NATIVEJIT_VERIFY
					NativeJitVerify(bi);
#else
					NativeJitLinkTo(bi);
					((NATIVEJITENTRY)nativejit->mEntry)(this, regs_ptr(), (void *)VMBaseDiff, bi->nativeentry);
#endif
				}
				else
#endif
				{
				const int r = bi->size % 4;
				di = bi->di + r;
				int n = (bi->size + 3) / 4;
				switch (r) {
				case 0: do {
						di += 4;
						di[-4].execute(this, di[-4].opcode);
				case 3: di[-3].execute(this, di[-3].opcode);
				case 2: di[-2].execute(this, di[-2].opcode);
				case 1: di[-1].execute(this, di[-1].opcode);
					} while (--n > 0);
				}
				}

#ifdef SHEEPSHAVER
				watch_event_queue();
#endif
				if (!spcflags().empty()) {
					if (!check_spcflags())
						goto return_site;

					// Look the block up again if the cache was invalidated
					if (spcflags().test(SPCFLAG_JIT_EXEC_RETURN)) {
						spcflags().clear(SPCFLAG_JIT_EXEC_RETURN);
						invalidated_cache = true;
#if PPC_NATIVE_JIT
						if (nativejit && nativejit->mFull)
							break;
#endif
						if ((bi = my_block_cache.find(pc())) == NULL)
							break;
						continue;
					}
				}

				if (bi->pc != pc()) {
					block_info *next = my_block_cache.fast_find(pc());
					if (next == NULL && (next = my_block_cache.find(pc())) == NULL)
						break;
					bi = next;
				}
			}
		}
#else
		goto do_interpret;
#endif
	}
#endif
  do_interpret:
	for (;;) {
		uint32 opcode = vm_read_memory_4(pc());
		const instr_info_t *ii = decode(opcode);
#if PPC_EXECUTE_DUMP_STATE
		if (dump_state)
			dump_instruction(opcode);
#endif
#if PPC_FLIGHT_RECORDER
		if (is_logging())
			record_step(opcode);
#endif
#ifdef __MINGW32__
		assert(ii->execute.default_call_conv_ptr() != 0);
#else
		assert(ii->execute.ptr() != 0);
#endif
		ii->execute(this, opcode);
#if PPC_EXECUTE_DUMP_STATE
		if (dump_state)
			dump_registers();
#endif
		if (!spcflags().empty()) {
			if (!check_spcflags())
				goto return_site;
			if (spcflags().test(SPCFLAG_JIT_EXEC_RETURN)) {
				spcflags().clear(SPCFLAG_JIT_EXEC_RETURN);
				invalidated_cache = true;
			}
		}
	}
  return_site:
	// Tell upper level we invalidated cache?
	if (invalidated_cache)
		spcflags().set(SPCFLAG_JIT_EXEC_RETURN);
	--execute_depth;
	// Nested execute() calls are host-created call frames (68K interrupts,
	// Mixed Mode and native thunks), not additional guest processors. DEC is
	// deferred while such a frame owns a saved register set, then reconsidered
	// by the outer architectural execution context.
	if (execute_depth == 1 && decrementer_pending)
		spcflags().set(SPCFLAG_CPU_DECREMENTER);
}

#if defined(CLASSICSMP) && CLASSICSMP
void powerpc_cpu::IdleWait(void)
{
	spcflags().clear(SPCFLAG_CPU_IDLE);
}
#endif

void powerpc_cpu::execute()
{
	execute(pc());
}

void powerpc_cpu::init_decode_cache()
{
#if PPC_DECODE_CACHE
	decode_cache = (block_info::decode_info *)vm_acquire(DECODE_CACHE_SIZE);
	if (decode_cache == VM_MAP_FAILED) {
		fprintf(stderr, "powerpc_cpu: Could not allocate decode cache\n");
		abort();
	}

	D(bug("powerpc_cpu: Allocated decode cache: %d KB at %p\n", DECODE_CACHE_SIZE / 1024, decode_cache));
	decode_cache_p = decode_cache;
	decode_cache_end_p = decode_cache + DECODE_CACHE_MAX_ENTRIES;
#if PPC_NATIVE_JIT
	nativejit = NULL;
	nativejitpaused = false;
#endif
#if FLIGHT_RECORDER
	// Leave enough room to last call to record_step()
	decode_cache_end_p -= 2;
#endif
#if PPC_EXECUTE_DUMP_STATE
	// Leave enough room to last calls to dump state functions
	decode_cache_end_p -= 2;
#endif
#endif
}

void powerpc_cpu::kill_decode_cache()
{
#if PPC_DECODE_CACHE
	vm_release(decode_cache, DECODE_CACHE_SIZE);
#endif
#if PPC_NATIVE_JIT
	if (nativejit)
		NativeJitFree((uint8 *)nativejit, NATIVEJIT_CODE_SIZE);
#endif
}

void powerpc_cpu::invalidate_cache()
{
	D(bug("Invalidate all cache blocks\n"));
#if PPC_DECODE_CACHE || PPC_ENABLE_JIT
	my_block_cache.clear();
	my_block_cache.initialize();
	spcflags().set(SPCFLAG_JIT_EXEC_RETURN);
#endif
#if PPC_ENABLE_JIT && DYNGEN_DIRECT_BLOCK_CHAINING
	// Every block (and every chain link between blocks) is gone;
	// in-flight chain resolution must not patch recycled memory
	cache_generation++;
#endif
#if PPC_ENABLE_JIT
	codegen.invalidate_cache();
#endif
#if PPC_DECODE_CACHE
	decode_cache_p = decode_cache;
#endif
#if PPC_NATIVE_JIT
	NativeJitReset();
#endif
}

void powerpc_block_info::invalidate()
{
#if PPC_DECODE_CACHE
	// Don't do anything if this is a predecoded block
	if (di)
		return;
#endif
#if DYNGEN_DIRECT_BLOCK_CHAINING
	// Unchain every block that resolved a direct jump to our entry point:
	// point each source's patched branch back at its resolver trampoline.
	// Sources live anywhere in the cache (cross-page chaining), so the
	// incoming dependency list is the only way to find them. Source code
	// stays mapped until a full cache flush, which never runs invalidate().
	while (dependency *d = deplist) {
		powerpc_block_info *sbi = (powerpc_block_info *)d->source;
		const int n = (int)(d - sbi->dep);
		link_info * const sli = &sbi->li[n];
		dg_set_jmp_target(sli->jmp_addr, sli->jmp_resolve_addr);
		remove_dep(d);
	}
	// Reset our own outgoing chains to their resolvers (this block may
	// still be executing -- invalidation can trigger from inside it) and
	// unlink them from the targets' incoming lists
	for (int i = 0; i < MAX_TARGETS; i++) {
		link_info * const tli = &li[i];
		if (tli->jmp_pc != INVALID_PC)
			dg_set_jmp_target(tli->jmp_addr, tli->jmp_resolve_addr);
	}
	remove_deps();
#endif
}

void powerpc_cpu::invalidate_cache_range(uintptr start, uintptr end)
{
	D(bug("Invalidate cache block [%08x - %08x]\n", start, end));
#if PPC_DECODE_CACHE || PPC_ENABLE_JIT
#if DYNGEN_DIRECT_BLOCK_CHAINING
	if (use_jit) {
		// Invalidate on page boundaries
		start &= -4096;
		end = (end + 4095) & -4096;
		D(bug("    at page boundaries [%08x - %08x]\n", start, end));
	}
#endif
	spcflags().set(SPCFLAG_JIT_EXEC_RETURN);
#if PPC_NATIVE_JIT
	const int removed = my_block_cache.clear_range(start, end, NativeJitRetireBlock, this);
#else
	const int removed = my_block_cache.clear_range(start, end, NULL, NULL);
#endif
#if PPC_ENABLE_JIT
	if (use_jit) {
		kpx_jit_range_invalidations++;
		kpx_jit_range_blocks_removed += removed;
	}
#else
	(void)removed;
#endif
#endif
}
