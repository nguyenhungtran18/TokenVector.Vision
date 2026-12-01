import io
p = r'D:\TokenVector.Vision\src\tokenvector\vision_fused.tkv'
t = open(p, encoding='utf-8', newline='').read()
start = t.index('    for y in range(dst_h):', t.index('def resize_normalize_chw_into('))
end = t.index('    return target', start)
new = '''    # 2026-11-30: parallel rows. Output rows are disjoint -> race-free.
    rz_src = src
    rz_dst = dst
    rz_off0 = off0_table
    rz_off1 = off1_table
    rz_ax0 = ax0_table
    rz_ax1 = ax1_table
    r = rz_put(0, float(src_w))
    r = rz_put(1, float(src_h))
    r = rz_put(2, float(dst_w))
    r = rz_put(3, float(channels))
    r = rz_put(4, float(input.stride_elems))
    r = rz_put(5, float(input.origin_x))
    r = rz_put(6, float(input.origin_y))
    r = rz_put(7, scale_y)
    r = rz_put(8, float(plane0))
    r = rz_put(9, float(plane1))
    r = rz_put(10, float(plane2))
    r = rz_put(11, scale0)
    r = rz_put(12, scale1)
    r = rz_put(13, scale2)
    r = rz_put(14, bias0)
    r = rz_put(15, bias1)
    r = rz_put(16, bias2)
    r = parallel_for(resize_row_worker, dst_h)
'''
t = t[:start] + new + t[end:]
open(p, 'w', encoding='utf-8', newline='').write(t)
print('patched parallel resize')
