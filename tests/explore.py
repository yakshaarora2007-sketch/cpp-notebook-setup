import sys; from base import *
H='#include <iostream>\n#include <vector>\n#include <string>\n#include <map>\n#include <stdexcept>\nusing namespace std;\n'
G={'basic':[H,'int x=5; cout<<x<<endl;','int main(){cout<<"hi"<<endl;return 0;}','main();','int main(){cout<<"hi2"<<endl;return 0;}','cout<<"alive";'],
'exc':[H,'try{throw runtime_error("boom");}catch(const exception& e){cout<<e.what();}','void f(){throw 5;}','try{f();}catch(int e){cout<<e;}','throw runtime_error("oops");','cout<<"alive";'],
'at':[H,'vector<int> v{1}; try{v.at(9);}catch(out_of_range& e){cout<<"oor";}'],
'null':[H,'int* p=nullptr; cout<<*p;','cout<<"alive";'],'printf':['#include <cstdio>\n#include <iostream>','printf("a "); std::cout<<"b "; printf("c ");'],
'mapk':[H+'struct K{int a; bool operator<(const K& o)const{return a<o.a;}};','map<K,int> m; m[K{1}]=2; cout<<m[K{1}];'],
'errns':[H,'namespace g{int a=1;}','namespace g{int b=zork;}','cout<<g::a;','#include <set>\nint q=zork;','std::cout<<"std ok";'],
'brace':[H,'int main(){ cout<<1;','cout<<"alive";'],
'dyn':[H+'#include <thread>','struct A{virtual ~A(){}}; struct B:A{int v=7;}; A* a=new B();','cout<<dynamic_cast<B*>(a)->v;','static thread_local int tl=3; cout<<tl;','thread t([]{cout<<"thr";}); t.join();'],
'format':['#include <format>\n#include <iostream>','std::cout<<std::format("{:.2f}",3.14159);'],
'bits':['#include <bits/stdc++.h>\nstd::cout<<1;'],
'clang':['__clang_version__','x']}
for n,r in run_all(G,sys.argv[1]):
    print(n.ljust(8),' | '.join(f'{s}:{o[:230]!r}' for s,o in r),flush=True)
