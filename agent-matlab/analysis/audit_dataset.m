function quality = audit_dataset(sessionFolder)
% Revisa integridad y genera una vista de los 21 ensayos.
manifest = readtable(fullfile(sessionFolder,'manifest.csv'),'TextType','string');
out = fullfile(sessionFolder,'analysis'); if ~isfolder(out), mkdir(out); end
n = height(manifest); rows = cell(n,8);
fig = figure('Visible','off','Color','w','Position',[50 50 1500 2200]);
tiles = tiledlayout(fig,7,3,'TileSpacing','compact','Padding','compact');
for k=1:n
    t=readtable(fullfile(sessionFolder,manifest.csv(k)),'TextType','string');
    x=table2array(t(:,compose('CH%d',0:7)));
    rmsValue=sqrt(mean(x(:).^2));
    saturation=mean(abs(x(:))>=0.99);
    zeroChannels=sum(std(x,0,1)<1e-6);
    validFraction=mean(t.label_valid);
    rows(k,:)={manifest.trial_id(k),manifest.pattern(k),height(t),...
        rmsValue,saturation,zeroChannels,validFraction,logical(manifest.usable(k))};
    ax=nexttile(tiles);
    tt=t.time_myo_s-t.time_myo_s(1);
    envelope=movmean(mean(abs(x),2),20);
    plot(ax,tt,envelope,'Color',[0.02 0.35 0.70],'LineWidth',1);
    ylim(ax,[0 max(0.05,1.1*max(envelope))]);
    xlim(ax,[0 max(tt(end),0.1)]);
    title(ax,sprintf('%s | %s',char(manifest.trial_id(k)),char(manifest.pattern(k))),...
        'Interpreter','none','FontSize',9);
    if contains(manifest.pattern(k),'then')
        switchIdx=find(diff(t.direction)~=0,1)+1;
        if ~isempty(switchIdx), xline(ax,tt(switchIdx),'r--'); end
    end
    grid(ax,'on');
end
xlabel(tiles,'Tiempo desde el inicio (s)');
ylabel(tiles,'Media |sEMG|, 8 canales');
exportgraphics(fig,fullfile(out,'signals_overview.png'),'Resolution',150);
close(fig);
quality=cell2table(rows,'VariableNames',{'trial_id','pattern','samples',...
    'rms','saturated_fraction','flat_channels','label_valid_fraction','manifest_usable'});
writetable(quality,fullfile(out,'quality.csv'));
end
