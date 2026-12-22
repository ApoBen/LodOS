<!-- TASLAK, GÖNDERİLMEDİ. Abdullah onaylamadan açma.
Bekleyen: zenithblue csf-v11/077 (SYSTEM scope) bizde de çözüyor mu? Çözüyorsa bu metin gereksiz; "077 G720'de de işe yaradı" diye kısa teşekkür yeter.
Hedef: https://github.com/zenithblue-oss/panvk-kbase-android/issues ya da asıl tabanımız https://github.com/JimVulkan/mali-panvk -->

**Title:** Exported KCPU sync_file fence stays unsignalled for 12-18 s when another process waits on it

I maintain LodOS (https://github.com/ApoBen/LodOS), a rootless Debian desktop on Android.

**Setup:** POCO X7 Pro (MT6899), Mali-G720 MC7 (arch 12, CSF), mali_kbase r49, not rooted. PanVK based on JimVulkan/mali-panvk 58f2c55, plus the KCPU fence export from zenithblue-oss/panvk-kbase-android csf-v11/075 and local patches. A Wayland compositor (zink on PanVK) imports the sync_file fences that client apps export.

**What happens:** Sometimes when an app starts, its exported fence is not signalled for 12.3 or 18.4 s (multiples of about 6.14 s). The compositor blocks on it, the whole desktop freezes, then recovers by itself. 6 of 20 app starts.

**State during a stall:** all three subqueues of the exporting process are stuck with work left (seqno 307, 313 submitted, fence needs 310), extract < insert, `active` 0, no error. The compositor's own queues are idle. This looks like a group suspended on SYNC_WAIT that misses its wake-up. I cannot read that state directly.

**What releases it:** one `KBASE_IOCTL_CS_EVENT_SIGNAL` from the exporting process, sent 3 s into the stall. In 4 stalls the fence signalled right after it.

**Workaround:** a thread in the exporting process watches exported fences and sends the event when one is late (first after 32 ms, backing off to 512 ms). 0 stalls in 40 app starts with the same test, and 0 in 15 more rounds with four other apps open.

**Limits:** one device only. The root cause is not located. Performance cost in games is not measured yet.
