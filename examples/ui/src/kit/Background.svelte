<!-- Soft animated mesh behind the page: three blurred colour blobs that drift slowly. -->
<div class="pointer-events-none fixed inset-0 -z-10 overflow-hidden" aria-hidden="true"
     style="background: linear-gradient(135deg, var(--bg-a), var(--bg-b) 55%, var(--bg-c));">
  <div class="absolute -left-24 -top-24 h-[28rem] w-[28rem] rounded-full bg-brand-500/40 blur-3xl animate-float"></div>
  <div class="absolute -right-20 top-1/3 h-[24rem] w-[24rem] rounded-full bg-sky/35 blur-3xl animate-float-slow"></div>
  <div class="absolute -bottom-32 left-1/4 h-[26rem] w-[26rem] rounded-full bg-peach/30 blur-3xl animate-float"></div>
  <div class="absolute inset-0 opacity-[0.035] mix-blend-overlay"
       style="background-image: url(&quot;data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='120' height='120'%3E%3Cfilter id='n'%3E%3CfeTurbulence baseFrequency='.9' numOctaves='2'/%3E%3C/filter%3E%3Crect width='120' height='120' filter='url(%23n)'/%3E%3C/svg%3E&quot;);"></div>
</div>
