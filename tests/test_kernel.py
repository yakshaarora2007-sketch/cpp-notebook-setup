"""Self-checking tests for an installed kernel.  python test_kernel.py [kernel]     '~x' means: output contains x"""
import platform, sys, threading, time, subprocess
from base import run_all, KernelManager
KERNEL = (sys.argv[1:] or ['cpp-notebook'])[0]; WIN = sys.platform == 'win32'
H='#include <iostream>\n#include <vector>\n#include <string>\n#include <map>\n#include <algorithm>\n#include <memory>\n#include <functional>\nusing namespace std;\n'
A=H+'#include <stdexcept>\n#include <typeinfo>\n#include <cstdio>\n#include <cmath>\n#include <cstdlib>\n'
M=H+'int main() { cout << "hello" << endl; return 0; }'
P=H+'struct Node{int v; Node* next;};\nint total=0;\nint sum(Node* n){ return n? n->v+sum(n->next):0; }\nint main(){\n  Node b{2,nullptr}, a{1,&b};\n  total+=sum(&a);\n  if(total==3) cout<<"ok "; else cout<<"bad ";\n  cout<<total<<endl;\n}'
K=H+'#include <unordered_map>\nstruct K{int a; bool operator==(const K& o) const{return a==o.a;} bool operator<(const K& o) const{return a<o.a;}};\nnamespace std{template<> struct hash<K>{size_t operator()(const K& k) const{return k.a;}};}'
T={
'main':[(M,'hello\n'),(M,'hello\n'),(M.replace('hello','ed'),'ed\n'),('main();','ed\n')],
'prog':[(P,'ok 3\n'),(P,'ok 3\n'),(P.replace('v+sum','v*10+sum'),'bad 30\n'),(P,'ok 3\n')],
'vars':[(H,''),('int x=5; vector<int> v{3,1,2};',''),('x++; v.push_back(9); cout<<x<<v.size();','64'),('int x=5; vector<int> v{3,1,2};',''),('cout<<x<<v.size();','53'),('string x="now";',''),('cout<<x;','now'),('double x=1.5;',''),('x','1.5\n')],
'fnvar':[(H,''),('int c=0;',''),('void inc(){ c++; }',''),('inc(); inc(); cout<<c;','2'),('int c=0;',''),('inc(); cout<<c;','1')],
'over':[(H,''),('int f(int a){return a+1;}',''),('f(1)','2\n'),('int f(int a){return a+100;}',''),('f(1)','101\n'),('double f(double a){return a/2;}',''),('cout<<f(1)<<" "<<f(3.0);','101 1.5'),('int f(int b){return b+200;}',''),('cout<<f(1)<<" "<<f(3.0);','201 1.5')],
'struct':[(H,''),('struct A{int q=1;};',''),('void show(A a){cout<<"q"<<a.q;}',''),('show(A{});','q1'),('struct A{int q=2;int w=3;};',''),('show(A{});','q2'),('void show(A a){cout<<"W"<<a.w;}',''),('A z; show(z);','W3'),('zork;','~undeclared'),('show(A{});','W3')],
'badedit':[(H,''),('struct A{int q=1;};',''),('int g(){return A{}.q;}',''),('struct A{int r=2;};','~earlier cells'),('cout<<A{}.r<<g();','21')],
'oper':[(H,''),('struct P{int x,y;};',''),('ostream& operator<<(ostream& o,const P& p){return o<<"("<<p.x<<","<<p.y<<")";}',''),('P p{1,2}; cout<<p;','(1,2)'),('ostream& operator<<(ostream& o,const P& p){return o<<"("<<p.x<<","<<p.y<<")";}',''),('P p{1,2}; cout<<p;','(1,2)'),('p','(1,2)\n'),('int k=1;',''),('string k="s";',''),('cout<<p<<k;','(1,2)s'),('struct P{int x,y,z=4;};',''),('P p{1,2}; cout<<p<<p.z<<"x"<<string("y");','(1,2)4xy')],
'show':[(A,''),('int y=6;',''),('y*7','42\n'),('vector<int>{1,2}','{ 1, 2 }\n'),('string("hey")','"hey"\n'),('map<string,int>{{"a",1}}','{ ("a", 1) }\n'),('y>3','true\n'),('sqrt(2.0)','1.41421\n'),('cout<<"no semi"','no semi'),('void g(){cout<<"g";}',''),('g()','g')],
'null':[(H,''),('int* volatile p=nullptr; cout<<*p;','~Segmentation'),('cout<<"a"<<endl;','a\n'),('cout<<*p;','~Segmentation'),('cout<<"b"<<7;','b7')],
'recurse':[(H,''),('int r(int n){ volatile char b[1000]; b[0]=1; return r(n+1)+b[0]; }',''),('r(0);','~Stack overflow'),('cout<<"a";','a'),('r(0);','~Stack overflow'),('cout<<"b";','b')],
'exit':[(A,''),('int main(){ cout<<"bye"; exit(0); }','bye'),('int main(){ exit(3); }','~code 3'),('abort();','~abort'),('cout<<"a";','a')],
'assert':[('#include <cassert>',''),('assert(1==2);','~Assertion failed: 1==2'),('1+1','2\n')],
'format':[('#include <format>\n#include <iostream>',''),('std::cout<<std::format("{:03} {} {:.2f}",7,"x",3.14159);','007 x 3.14')],
'bits':[('#include <bits/stdc++.h>\nusing namespace std;\nint main(){ vector<int> v(10); iota(v.begin(),v.end(),0); reverse(v.begin(),v.end()); cout<<*find(v.begin(),v.end(),4)<<count(v.begin(),v.end(),3)<<*max_element(v.begin(),v.end()); }','419')],
'static':[(H,''),('struct L{L(){cout<<"c";}~L(){}}; L& inst(){ static L l; return l; }',''),('inst(); inst(); L* b=new L[2]; delete[] b;','ccc'),('thread_local int tl=3; tl++; cout<<tl;','4')],
'undef':[(H,''),('int nope(int);',''),('cout<<nope(1);','~undefined'),('cout<<8<<endl;','8\n'),('int nope(int a){return a;}',''),('cout<<nope(8);','8')],
'tmplerr':[(H,''),('template<class T> void bad(T t){ t.zork(); }',''),('cout<<"no";bad(3);','~zork'),('cout<<"a"<<7;','a7')],
'argv':[(H+'int main(int argc,char** argv){ cout<<argc<<argv[0]; }','1cell'),(H+'int main(){ throw 42; }','~int: 42')],
'exc':[(A,''),('try{ throw runtime_error("boom"); }catch(const exception& e){ cout<<e.what(); }','boom'),('int r=0;',''),('try{ throw 5; }catch(int e){ r=e; }',''),('r','5\n'),('throw runtime_error("oops");','~std::runtime_error: oops'),('try{ vector<int> v{1}; cout<<v.at(9); }catch(const out_of_range& e){ cout<<"oor"; }','oor')],
'nested':[(A,''),('struct D{~D(){cout<<"~D ";}}; struct My:runtime_error{int code; My(int c):runtime_error("my"),code(c){}};',''),('void f(int n){ D d; if(n==0) throw My(42); f(n-1);}',''),('try{ try{ f(2); }catch(My& m){ cout<<"re "; throw; } }catch(exception& e){ cout<<e.what(); }','=~D ~D ~D re my'),('try{ f(0); }catch(My m){ cout<<m.code; }','=~D 42')],
'types':[(A,''),('void a(){throw runtime_error("ra");} void b(){throw logic_error("lb");}\nvoid d(){throw string("str");} void e(){throw "lit";}',''),('void go(void(*f)()){ try{ f(); }catch(runtime_error& r){cout<<"R";}catch(exception& e){cout<<"E";}catch(string s){cout<<s;}catch(const char* p){cout<<p;} }',''),('go(a);go(b);go(d);go(e);','REstrlit')],
'dyn':[(A,''),('struct A1{virtual ~A1(){}}; struct B1:A1{int v=7;}; struct C1:A1{};',''),('A1* a=new B1(); A1* c=new C1();',''),('cout<<dynamic_cast<B1*>(a)->v<<(dynamic_cast<B1*>(c)==nullptr)<<(typeid(*a)==typeid(B1));','711')],
'noexcept':[(H,''),('void f() noexcept { throw 1; }',''),('f();','ERR'),('cout<<"a";','a')],
'thread':[(H+'#include <thread>\n#include <mutex>\n#include <future>\n#include <chrono>\n#include <atomic>',''),('mutex m; int n=0; vector<thread> ts; for(int i=0;i<4;i++) ts.emplace_back([]{ for(int k=0;k<100;k++){ lock_guard<mutex> g(m); ++n; } }); for(auto& t:ts) t.join(); cout<<n;','400'),('cout<<async([]{return 7;}).get();','7'),('this_thread::sleep_for(chrono::milliseconds(5)); cout<<1;','1'),('thread t([]{ throw 1; }); t.join();','~thread'),('cout<<"a";','a')],
'class':[(H+'class S{ int d[3]; int n; public: S():n(0){} void push(int x){ if(n==3) throw overflow_error("full"); d[n++]=x; } int size() const {return n;} };\ntemplate<typename T> T add(T a,T b){return a+b;}\nenum class C{R,G};\nint main(){ S s; try{ for(int i=0;i<5;i++) s.push(i); }catch(const overflow_error& e){ cout<<e.what()<<s.size(); } cout<<add(2,3)<<add(string("a"),string("b"))<<(int)C::G; auto f=[&](int x){return x+s.size();}; cout<<f(1); }','full35ab14')]*2,
'define':[(H+'#define N 5\nint arr[N];\nint main(){ for(int i=0;i<N;i++) arr[i]=i*i; cout<<arr[4]; }','16')]*2,
'hash':[(K,''),('unordered_map<K,int> m; m[K{1}]=2; cout<<m[K{1}];','2'),('map<K,int> n; n[K{1}]=3; cout<<n[K{1}];','3')],
'inc':[('#include <iostream>\nusing namespace std;',''),('#include <set>\nint main(){ cout<<zork; }','~zork'),('cout<<"b";','b'),('#include <list>\nint main(){ cout<<1; ','~never closed'),('set<int> s{1}; cout<<s.size();','1')],
'stdio':[(A,''),('printf("a%d ",1); cout<<"b "; puts("c"); fprintf(stdout,"d"); cout<<"e";','a1 b c\nde'),('fprintf(stderr,"E"); clog<<"L";','EL')],
'enum':[('enum Color{RED,GREEN};',''),('Color c=GREEN;',''),('enum Color{RED,GREEN,BLUE};',''),('Color c=BLUE;',''),('(int)c','2\n')],
'after_error':[(H,''),('inline auto z1() { return zork(1); }','~zork'),('cout<<1;','1'),('auto z2() { return undefined_thing; }','~undefined_thing'),('int k=4;',''),('k','4\n')],
'recur':[(H,''),('int fib(int n){ return n<2?n:fib(n-1)+fib(n-2); }',''),('fib(10)','55\n'),('int fib(int k){ if(k<2) return k; return fib(k-1)+fib(k-2)+1; }',''),('fib(3)','4\n')],
}
if platform.machine().lower() in ('x86_64', 'amd64'): T['div0']=[(H,''),('volatile int z=0;',''),('cout<<5/z;','~division by zero'),('cout<<"a";','a')]
bad = n = 0
def check(ok, *what):
    global bad, n; n += 1
    if not ok: bad += 1; print('FAIL', *what, flush=True)
# Visual Studio 14.52's <format> needs a newer clang than xeus-cpp 0.10 contains; g++ before 13 has no <format>
KNOWN = 'call to implicitly-deleted default constructor' if WIN else "'format' file not found"
for name, res in run_all({k: [c for c, _ in v] for k, v in T.items()}, KERNEL):
    for i, (c, e) in enumerate(T[name]):
        st, got = res[i] if i < len(res) else ('MISSING', '')
        ok = got == e[1:] if e[:1] == '=' else e[1:] in got if e[:1] == '~' else got.startswith('ERR') if e == 'ERR' else got == e
        if name == 'format' and KNOWN in got: print('known limit: std::format is not available with this C++ library'); break
        check(st == 'ok' and ok, name, i, repr(c[-90:]), 'want', repr(e), 'got', st, repr(got[:500]))
# Interactive parts: stop button, input, completion
km = KernelManager(kernel_name=KERNEL); km.start_kernel(stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); kc = km.client(); kc.start_channels(); kc.wait_for_ready(timeout=60)
def go(code, stop=False, answers=()):
    out, ans = [], list(answers)
    if stop: threading.Timer(1.5, km.interrupt_kernel).start()
    try: kc.execute_interactive(code, allow_stdin=True, timeout=12, output_hook=lambda m: out.append(m['content'].get('text') or m['content'].get('evalue') or ''), stdin_hook=lambda m: kc.input(ans.pop(0) if ans else ''))
    except Exception as e: return '%s alive=%s' % (type(e).__name__, km.is_alive())
    return ''.join(out)
def complete(c):
    kc.complete(c, len(c)); return kc.get_shell_msg(timeout=20)['content']['matches']
go(A + '#include <thread>\n#include <chrono>\nstruct Point{int xcoord; int ycoord;}; Point pp; int counter=42; vector<int> nums;')
for loop in ('volatile int z=0; while(true) { z=z+1; }', 'int main(){ long long s=0; while(1){ vector<int> v(100); s+=v.size(); } }', 'for(;;) cout<<"";', 'for(;;) this_thread::sleep_for(chrono::seconds(100));'):
    g = go(loop, stop=True); check('Interrupted' in g, 'stop', loop, repr(g)); g = go('cout<<counter;'); check(g == '42', 'after stop', repr(g))
for code, ans, want in (('int a,b; cin>>a>>b; cout<<a+b;', ['3 4'], '7'), ('string l; getline(cin,l); cout<<"["<<l<<"]";', ['one line'], '[one line]'), ('int i; double d; char s[20]; int k=scanf("%d %lf %19s",&i,&d,s); printf("%d|%d|%.2f|%s",k,i,d,s);', ['12 3.5', 'bob'], '3|12|3.50|bob')):
    g = go(code, answers=ans); check(g == want, 'input', code, 'want', repr(want), 'got', repr(g))
for c, want in (('coun', 'counter'), ('pp.xc', 'xcoord'), ('nums.pus', 'push_back'), ('string ss; ss.subs', 'substr'), ('int main(){\n  Point q;\n  q.yc', 'ycoord')):
    g = complete(c); check(want in g, 'complete', repr(c), 'want', want, 'got', g[:8])
t = time.time(); wrong = 0
for i in range(20):
    g = go(f'struct Q{{int a={i}; int e{i}=1;}};\nint val(Q q){{return q.a;}}\nint main(){{ cout<<val(Q{{}}); }}')
    if g != str(i): wrong += 1; print('edit', i, repr(g[:600]))
    if i % 4 == 0: go('cout<<nonsense;')
check(not wrong, 'edits', wrong); kc.stop_channels(); km.shutdown_kernel(now=True)
print(n, 'checks,', bad, 'failed'); sys.exit(bool(bad))
