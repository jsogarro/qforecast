/ target_transforms.q — Fixed target-transform spec constructors wrapping core C7a (.fc)

.mlf.differences:{[lags]
  .fc.diff lags
 };

.mlf.local_standard:{[opts]
  .fc.standard[$[(::)~opts; ()!(); opts]]
 };

.mlf.local_minmax:{[opts]
  .fc.minmax[$[(::)~opts; ()!(); opts]]
 };

.mlf.local_robust:{[opts]
  o:$[(::)~opts; ()!();
      -11h=type opts; (enlist `scale)!enlist opts;
      opts];
  .fc.robust o
 };

.mlf.global_transform:{[fit;transform;inverse]
  .fc.global[fit; transform; inverse]
 };
