# `^` negates a set of tr, delete, count and squeeze only when more
# follows it.
p "a^c".tr("^", "x"), "abc".tr("^", "x"), "a^c".delete("^"), "a^c".count("^"), "a^^c".squeeze("^")
p "aabbc".tr("^b", "é"), "aabbc".tr_s("^b", "x"), "abcabc".tr_s("a-c", "é"), "aabbc".tr_s("ab", "xx")
p "a^b".tr("b^", "xy"), "a-b".tr("-", "+"), "a^b".delete("^b")
