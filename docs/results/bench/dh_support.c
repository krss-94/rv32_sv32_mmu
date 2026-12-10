#include <stdarg.h>
extern void *memcpy(void*,const void*,unsigned int);
static void putc_uart(char c){ *(volatile unsigned char *)0x80000000u = (unsigned char)c; }
static void puts_u(const char *s){ while(*s) putc_uart(*s++); }
static void putnum(unsigned long v, int base, int neg){
  char b[34]; int i=0; if(neg){ putc_uart('-'); }
  if(v==0) b[i++]='0';
  while(v){ unsigned d=v%base; b[i++]=d<10?'0'+d:'a'+d-10; v/=base; }
  while(i) putc_uart(b[--i]);
}
void dh_vprintf(const char *f, va_list ap){
  for(; *f; f++){
    if(*f!='%'){ putc_uart(*f); continue; }
    f++; while(*f=='l') f++;
    switch(*f){
      case 'd': { long v=va_arg(ap,int); if(v<0) putnum((unsigned long)-v,10,1); else putnum(v,10,0); break; }
      case 'u': putnum(va_arg(ap,unsigned),10,0); break;
      case 'x': putnum(va_arg(ap,unsigned),16,0); break;
      case 'c': putc_uart((char)va_arg(ap,int)); break;
      case 's': puts_u(va_arg(ap,char*)); break;
      case '%': putc_uart('%'); break;
      default: putc_uart('?'); break;
    }
  }
}
int printf(const char *f, ...){ va_list ap; va_start(ap,f); dh_vprintf(f,ap); va_end(ap); return 0; }
static unsigned int g_t[8]; static int g_n;
unsigned int dh_rd_mcycle(void){ unsigned int c; __asm__ volatile("csrr %0, 0xB00":"=r"(c)); if(g_n<8) g_t[g_n++]=c; return c; }
void setStats(int en){
  if(!en && g_n>=2){ printf("DHRY_CYCLES=%u\n", g_t[g_n-1]-g_t[g_n-2]); }
}
