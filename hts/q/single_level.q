/ single_level.q — Single-level hierarchical reconciliation methods (.hts)
/ Implements BottomUp, TopDown (forecast_proportions, average_proportions,
/ proportion_averages), and MiddleOut over the compact summing structure S.

.hts._TD_METHODS:`forecast_proportions`average_proportions`proportion_averages;
.hts._RECONCILERS:(0#`)!();

.hts._sanitize_name:{[s]
  `$ssr[ssr[ssr[string s;"/";"_"];"-";"_"];" ";"_"]
 };

.hts._check_rec_name:{[o;def]
  if[not `name in key o; :def];
  nm:o`name;
  .fc.validate[(-11h=type nm) and not null nm; "name must be a non-null symbol atom"];
  nm
 };

.hts._norm_tags:{[s;tags]
  .fc.validate[(99h=type tags) and (0<count tags) and (11h=type key tags) and not any null key tags;
    "tags must be a non-empty dictionary with non-null symbol keys"];
  sids:s`ids;
  ks:key tags;
  ridxs:{[sids;v]
    svs:$[-11h=type v; enlist v;
          11h=type v; v;
          [.fc.validate[0b; "tags values must be symbol lists"]; 0#`]];
    .fc.validate[(0<count svs) and (not any null svs) and (count svs)=count distinct svs;
      "each tags level must contain distinct non-null symbols"];
    .fc.validate[all svs in sids; "tags contains unknown series id"];
    asc sids?svs
   }[sids] each value tags;
  all_r:raze ridxs;
  .fc.validate[((count all_r)=count sids) and (count distinct all_r)=count sids;
    "tags levels must disjointly partition S`ids"];
  ord:iasc flip (count each ridxs; min each ridxs);
  `names`rows!(ks ord; ridxs ord)
 };

/ ---------------------------------------------------------------------------
/ Reconciler constructors (bound via .fc.register in hts/q/load.q)
/ ---------------------------------------------------------------------------
.hts._bottom_up:{[opts]
  o:$[(::)~opts; (0#`)!(); .fc._opts[opts; enlist `name]];
  nm:.hts._check_rec_name[o; `bottom_up];
  `name`method`opts!(nm; `bottom_up; (0#`)!())
 };

.hts._top_down:{[opts]
  o:.fc._opts[opts; `method`name];
  .fc.validate[`method in key o; "missing required option: method"];
  m:o`method;
  .fc.validate[(-11h=type m) and m in .hts._TD_METHODS; "unknown top_down method: ",-3!m];
  nm:.hts._check_rec_name[o; `$"top_down_",string m];
  `name`method`opts!(nm; `top_down; (enlist `method)!enlist m)
 };

.hts._middle_out:{[opts]
  o:.fc._opts[opts; `middle_level`top_down_method`name];
  .fc.validate[`middle_level in key o; "missing required option: middle_level"];
  .fc.validate[`top_down_method in key o; "missing required option: top_down_method"];
  ml:o`middle_level;
  tdm:o`top_down_method;
  .fc.validate[(-11h=type ml) and not null ml; "middle_level must be a non-null symbol atom"];
  .fc.validate[(-11h=type tdm) and tdm in .hts._TD_METHODS; "unknown top_down_method: ",-3!tdm];
  def:`$"middle_out_",(string .hts._sanitize_name ml),"_",string tdm;
  nm:.hts._check_rec_name[o; def];
  `name`method`opts!(nm; `middle_out; `middle_level`top_down_method!(ml; tdm))
 };

/ ---------------------------------------------------------------------------
/ Reconciliation kernels: (S; yh; yi; tags; opts) -> reconciled ns x h matrix
/ ---------------------------------------------------------------------------
.hts._fp_bottom_up:{[s;yh;yi;tags;opts]
  ns:count s`ids;
  nb:count s`bottom;
  .hts._sum_up[s; (ns-nb)_yh]
 };

.hts._td_fp_step:{[ix;yh;nb;lvls;rec;k]
  lvp:lvls k;
  lvc:lvls k+1;
  b2p:@[nb#0N; raze ix lvp; :; raze {[p;c] c#p}'[lvp; count each ix lvp]];
  g:group b2p first each ix lvc;
  ps:key g;
  chs:lvc each value g;
  upd:{[yh;rec;p;ch]
    fp:rec p;
    yv:yh ch;
    cs:$[1=count ch; first yv; .hts._kahan each flip yv];
    mx:$[1=count ch; abs first yv; max abs yv];
    zero_d:(0f=cs) or 0f>=(abs cs)-1e-8*mx;
    eq:fp%`float$count ch;
    {[fp;cs;zero_d;eq;v] ?[zero_d; eq; fp*v%cs]}[fp;cs;zero_d;eq] each yv
   }[yh;rec]'[ps; chs];
  @[rec; raze chs; :; raze upd]
 };

.hts._td_props_for_root:{[m;y_top;y_blist]
  keep:not (null y_top) or any null y_blist;
  .fc.validate[any keep; "no complete historical periods for top_down proportions"];
  ix:where keep;
  y_top:y_top ix;
  y_blist:{[ix;v] v ix}[ix] each y_blist;
  if[m~`average_proportions;
    .fc.validate[not all (null y_top) or 0f=y_top; "zero historical total for top_down proportions"];
    props:{[yt;yb]
      .fc.validate[not any (0f=yt) and not (null yb) or 0f=yb;
        "zero historical total with non-zero bottom observation"];
      rat:?[(null yt) or (null yb) or 0f=yt; 0n; yb%yt];
      .fc.validate[not all null rat; "zero historical total for top_down proportions"];
      avg rat
     }[y_top] each y_blist;
    .fc.validate[not any (null props) or (abs props)=0w; "non-finite top_down proportions"];
    :props];
  m_top:avg y_top;
  .fc.validate[(not null m_top) and (abs m_top)<0w; "invalid historical total for top_down proportions"];
  .fc.validate[not 0f=m_top; "zero historical total for top_down proportions"];
  m_bs:avg each y_blist;
  .fc.validate[not any (null m_bs) or (abs m_bs)=0w; "all-null or non-finite bottom series in fitted table"];
  props:m_bs%m_top;
  .fc.validate[not any (null props) or (abs props)=0w; "non-finite top_down proportions"];
  props
 };

.hts._fp_top_down:{[s;yh;yi;tags;opts]
  m:opts`method;
  sids:s`ids;
  ix:s`idx;
  ns:count sids;
  nb:count s`bottom;
  h:count first yh;
  nt:.hts._norm_tags[s; tags];
  lvls:nt`rows;
  tops:first lvls;
  if[m~`forecast_proportions;
    rec0:@[ns#enlist h#0f; tops; :; yh tops];
    :.hts._td_fp_step[ix;yh;nb;lvls]/[rec0; til (count lvls)-1]];
  .fc.validate[not (::)~yi; "fitted table is required for top_down method: ",string m];
  boff:ns-nb;
  ybot:nb#enlist h#0f;
  k:0;
  while[k<count tops;
    r:tops k;
    leaves:ix r;
    props:.hts._td_props_for_root[m; yi r; yi boff+leaves];
    yhr:yh r;
    ybot:@[ybot; leaves; :; {[yhr;p] p*yhr}[yhr] each props];
    k+:1];
  .hts._sum_up[s; ybot]
 };

.hts._fp_middle_out:{[s;yh;yi;tags;opts]
  ml:opts`middle_level;
  tdm:opts`top_down_method;
  .fc.validate[ml in key tags; "middle_level not found in tags: ",string ml];
  nt:.hts._norm_tags[s; tags];
  lnms:nt`names;
  lvls:nt`rows;
  mid_i:lnms?ml;
  cut_nodes:lvls mid_i;
  sids:s`ids;
  ix:s`idx;
  ns:count sids;
  nb:count s`bottom;
  h:count first yh;
  rec:@[ns#enlist h#0f; cut_nodes; :; yh cut_nodes];
  b2k:@[nb#0N; raze ix cut_nodes; :; raze {[k;c] c#k}'[til count cut_nodes; count each ix cut_nodes]];
  if[mid_i<(count lvls)-1;
    sub_lnms:mid_i _ lnms;
    sub_lvls_all:mid_i _ lvls;
    parts:{[b2k;ix;lv] group b2k first each ix lv}[b2k;ix] each -1_sub_lvls_all;
    td_opts:(enlist `method)!enlist tdm;
    k:0;
    while[k<count cut_nodes;
      m:cut_nodes k;
      leaves:asc `long$ix m;
      sub_up:{[lv;g;k] lv g k}'[-1_sub_lvls_all; parts; (count parts)#k];
      sub_lv_rows:sub_up,enlist (ns-nb)+leaves;
      sub_nodes:raze sub_lv_rows;
      sub_ix:{[leaves;r] leaves?r}[leaves] each ix sub_nodes;
      sub_s:`ids`bottom`idx!(sids sub_nodes; (s`bottom) leaves; sub_ix);
      sub_tags:sub_lnms!{[sids;r] sids r}[sids] each sub_lv_rows;
      sub_yi:$[(::)~yi; ::; yi sub_nodes];
      sub_rec:.hts._fp_top_down[sub_s; yh sub_nodes; sub_yi; sub_tags; td_opts];
      rec:@[rec; sub_nodes; :; sub_rec];
      k+:1]];
  if[mid_i>0;
    b2m:cut_nodes b2k;
    ancs:raze mid_i#lvls;
    anc_vals:{[ix;rec;b2m;a]
      ms:distinct b2m ix a;
      $[1=count ms; rec first ms; .hts._kahan each flip rec ms]
     }[ix;rec;b2m] each ancs;
    rec:@[rec; ancs; :; anc_vals]];
  rec
 };

.hts._RECONCILERS[`bottom_up]:`insample`strict`fn!({[o] 0b}; 0b; .hts._fp_bottom_up);
.hts._RECONCILERS[`top_down]:`insample`strict`fn!(
  {[o] (o`method) in `average_proportions`proportion_averages};
  1b;
  .hts._fp_top_down);
.hts._RECONCILERS[`middle_out]:`insample`strict`fn!(
  {[o] (o`top_down_method) in `average_proportions`proportion_averages};
  1b;
  .hts._fp_middle_out);
