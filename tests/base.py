"""Runs groups of cells, each group in its own kernel, several at a time."""
import queue, re, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
from jupyter_client.manager import KernelManager
def run(name, cells, kernel, ready=60, limit=40):
    km = KernelManager(kernel_name=kernel); km.start_kernel(stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    kc = km.client(); kc.start_channels(); res = []
    try:
        kc.wait_for_ready(timeout=ready)
        for c in cells:
            mid = kc.execute(c); out = ''; t = time.time(); st = None
            while st is None:
                try: m = kc.get_iopub_msg(timeout=.5)
                except queue.Empty:
                    pr = km.provisioner.process
                    if pr is None or pr.poll() is not None: st = 'DIED %s' % (pr and pr.returncode)
                    elif time.time() - t > limit: st = 'HANG'
                    continue
                if m['parent_header'].get('msg_id') != mid: continue
                k, ty = m['content'], m['msg_type']
                if ty == 'stream': out += k['text']
                elif ty in ('execute_result', 'display_data'): out += str(k['data'].get('text/plain'))
                elif ty == 'error': out += 'ERR ' + k['evalue'][:3000]
                elif ty == 'status' and k['execution_state'] == 'idle': st = 'ok'
            res.append((st, out))
            if st != 'ok': break
    except Exception as e: res.append((type(e).__name__, str(e)))
    finally:
        kc.stop_channels(); km.shutdown_kernel(now=True)
    return name, res
def run_all(groups, kernel, workers=3):
    with ThreadPoolExecutor(workers) as ex: yield from ex.map(lambda kv: run(kv[0], kv[1], kernel), groups.items())
