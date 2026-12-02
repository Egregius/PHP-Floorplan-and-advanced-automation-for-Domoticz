<?php
foreach (array('living','badkamer') as $kamer) {
    ${'dif'.$kamer}=number_format($d[$kamer.'_temp']->s+$d[$kamer.'_temp']->i-$d[$kamer.'_set']->s,1);
    if (${'dif'.$kamer}<$difgas) $difgas=${'dif'.$kamer};
}

$aanna = (1/(21-$d['buiten_temp']->s))*6000; if ($aanna<1000) $aanna=1000;
$uitna  = (21-$d['buiten_temp']->s)*60; if ($uitna<1195) $uitna=1195; elseif ($uitna>2395) $uitna=2395;
$pastbrander = past('brander');

//lg('temp = '.$d['living_temp']->s.' trend = '.$d['living_temp']->i.' difliving = '.$difliving.' difgas = '.$difgas.' pastbrander = '.$pastbrander.' aanna = '.$aanna);

if ($difgas <= -1 && $d['brander']->s=="Off" && $pastbrander>$aanna*0.5 && $d['n']>-500 && $d['buiten_temp']->s<=10) sw('brander','On','difgas='.$difgas.' aanna='.$aanna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas <= -0.5 && $d['brander']->s=="Off" && $pastbrander>$aanna*0.6 && $d['n']>-500 && $d['buiten_temp']->s<=9) sw('brander','On','difgas='.$difgas.' aanna='.$aanna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas <= -0.4 && $d['brander']->s=="Off" && $pastbrander>$aanna*0.7 && $d['n']>-500 && $d['buiten_temp']->s<=8) sw('brander','On','difgas='.$difgas.' aanna='.$aanna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas <= -0.3 && $d['brander']->s=="Off" && $pastbrander>$aanna*0.8 && $d['n']>-500 && $d['buiten_temp']->s<=7) sw('brander','On','difgas='.$difgas.' aanna='.$aanna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas <= -0.2 && $d['brander']->s=="Off" && $pastbrander>$aanna*0.9 && $d['n']>-500 && $d['buiten_temp']->s<=6) sw('brander','On','difgas='.$difgas.' aanna='.$aanna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas <= -0.1 && $d['brander']->s=="Off" && $pastbrander>$aanna && $d['n']>-500 && $d['buiten_temp']->s<=5) sw('brander','On','difgas='.$difgas.' aanna='.$aanna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas >= 0 && $d['brander']->s=="On" && $pastbrander>$uitna) sw('brander','Off','difgas='.$difgas.' uitna='.$uitna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas >= -0.1 && $d['brander']->s=="On" && $pastbrander>$uitna*1.5) sw('brander','Off','difgas='.$difgas.' uitna='.$uitna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas >= -0.2 && $d['brander']->s=="On" && $pastbrander>$uitna*2) sw('brander','Off','difgas='.$difgas.' uitna='.$uitna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas >= -0.3 && $d['brander']->s=="On" && $pastbrander>$uitna*3) sw('brander','Off','difgas='.$difgas.' uitna='.$uitna.' '.basename(__FILE__) . ':' . __LINE__);
elseif ($difgas >= -0.4 && $d['brander']->s=="On" && $pastbrander>$uitna*4) sw('brander','Off','difgas='.$difgas.' uitna='.$uitna.' '.basename(__FILE__) . ':' . __LINE__);

