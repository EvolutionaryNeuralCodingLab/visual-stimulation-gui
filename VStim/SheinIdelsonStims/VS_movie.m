classdef VS_movie < VStim
    properties (SetAccess=public)
        playAsImgSequence = false;
        randomize = false;
        loops = 1;
        skipFrames = 0;
        initialFrozenFrames = 0;
        nVideos = 0;
    end
    properties (SetObservable, SetAccess=public)
        rotation = 0;
    end
    properties (Constant)
        CMloadMovieTxt='Select all movie files at once; nVideos is counted automatically. Images form one frame sequence.';
        CMsaveVideoAsSingleImagesTxt='save single movie images as presented on the screen';
        
        skipFramesTxt='Show movie in lower temporal resolution than screen refresh by skipping n frames per frame (e.g. use 1 for showing 30Hz movie on 60Hz display)';
        playAsImgSequenceTxt='Play movie using the ptb movie function or as sequence of textures (frames)';
        rotationTxt='The angle for visual field rotation (clockwise)';
        nMoviesTxt='the number of movies to play';
        nVideosTxt='Number of loaded videos, counted automatically by loadMovie';
        remarks={'Categories in stimuli are: speed, rotateDots, rotationZoomDirection'};
    end
    properties (SetAccess=protected)
        movieSequence
        movTex
        movPtr
        movDuration
        movFps
        movWidth
        movHeight
        movFrameCount
        movAspectRatio
        movieFileName
        movPathName
        movieCatalog = struct('index',{},'name',{},'folder',{},'fullPath',{}, ...
            'sourceType',{},'frameNames',{},'framePaths',{});
    end
    properties (Hidden, SetAccess=protected)
        flip
        stim
        flipEnd
        miss
        syncTime
    end
    
    methods
        
        function obj=run(obj)
            obj.collectBallData();
            assert(~isempty(obj.movieCatalog),'VS_movie:NoMovies', ...
                'Use loadMovie to select and load the videos before running.');
            obj.nVideos=numel(obj.movieCatalog);
            obj.playAsImgSequence=strcmp(obj.movieCatalog(1).sourceType,'imageSequence');
            
            obj.nTotTrials=obj.trialsPerCategory*obj.nVideos;
            
            %calculate sequence of positions and times
            obj.movieSequence=reshape(repmat(1:obj.nVideos,obj.trialsPerCategory,1),1,size(repmat(1:obj.nVideos,obj.trialsPerCategory,1),1)*size(repmat(1:obj.nVideos,obj.trialsPerCategory,1),2));
            
            
            %randomize
            if obj.randomize
                randomPermutation=randperm(obj.nTotTrials);
                obj.movieSequence=obj.movieSequence(randomPermutation);
            end
            
            %run test Flip (usually this first flip is slow and so it is not included in the anlysis
            obj.syncMarkerOn = false;
            Screen('FillRect',obj.PTB_win,obj.visualFieldBackgroundLuminance);
            Screen('DrawTexture',obj.PTB_win,obj.masktexOff);
            Screen('Flip',obj.PTB_win);
            
            if obj.simulationMode
                disp('Simulation mode finished running');
                return;
            end
            maxFrameCount=obj.initialFrozenFrames+max(obj.movFrameCount)*obj.loops;
            
            obj.flip=nan(obj.nTotTrials,maxFrameCount);
            obj.stim=nan(obj.nTotTrials,maxFrameCount);
            obj.flipEnd=nan(obj.nTotTrials,maxFrameCount);
            obj.miss=nan(obj.nTotTrials,maxFrameCount);
            
            tFrame=( 0 : ((obj.skipFrames+1)*obj.ifi) : (( (obj.skipFrames+1)*obj.ifi)*(maxFrameCount-1)) )';
            frameIdx=[ones(1,obj.initialFrozenFrames) 1:max(obj.movFrameCount)];
            
            save tmpVSFile obj; %temporarily save object in case of a crash
            disp('Session starting');
            
            %main loop - start the session
            obj.sendTTL(1,true); %session start trigger (also triggers the recording start)
                       
            WaitSecs(obj.preSessionDelay); %pre session wait time
            for i=1:obj.nTotTrials
                currMovie=obj.movieSequence(i);
                obj.sendTTL(2,true); %session start trigger (also triggers the recording start)
                
                frameTTL=true;
                if ~obj.playAsImgSequence
                    frameCounter = 0;
                    dstRect = obj.getMovieDestinationRect(currMovie,1);
                    for k=1:obj.loops
                        Screen('SetMovieTimeIndex', obj.movPtr(currMovie), 0);
                        Screen('PlayMovie', obj.movPtr(currMovie), 1, 0, 0);
                        while true
                            [tex, ~] = Screen('GetMovieImage', obj.PTB_win, obj.movPtr(currMovie), 1);
                            if tex <= 0
                                break;
                            end
                            frameCounter = frameCounter+1;
                            Screen('DrawTexture',obj.PTB_win,tex,[],dstRect,obj.rotation);
                            obj.applyBackgound;
                            [obj.flip(i,frameCounter),obj.stim(i,frameCounter),obj.flipEnd(i,frameCounter),obj.miss(i,frameCounter)]=Screen('Flip',obj.PTB_win);
                            Screen('Close',tex);
                            obj.sendTTL(3,frameTTL);
                            frameTTL=~frameTTL;
                        end
                        Screen('PlayMovie', obj.movPtr(currMovie), 0);
                    end
                else
                    for k=1:obj.loops
                        tFrameTmp=tFrame+GetSecs+obj.ifi/2;
                        currFrameIdx=[ones(1,obj.initialFrozenFrames) 1:obj.movFrameCount(currMovie)];
                        for j=currFrameIdx
                            % Update display
                            Screen('DrawTexture',obj.PTB_win,obj.movTex(j,currMovie),[],obj.getMovieDestinationRect(currMovie,1),obj.rotation);
                            obj.applyBackgound;
                            
                            [obj.flip(i,j),obj.stim(i,j),obj.flipEnd(i,j),obj.miss(i,j)]=Screen('Flip',obj.PTB_win,tFrameTmp(j));
                            obj.sendTTL(3,frameTTL);
                            frameTTL=~frameTTL;
                        end
                    end
                end
                [endSessionTime]=GetSecs;
                obj.sendTTL(3,false);
                
                % Start wait: Code here is run during the waiting for the new session
                obj.syncMarkerOn = true; %
                
                % End wait
                disp(['Trial ' num2str(i) '/' num2str(obj.nTotTrials)]);
                
                %check if stimulation session was stopped by the user
                [keyIsDown, ~, keyCode] = KbCheck;
                if keyCode(obj.escapeKeyCode)
                    obj.lastExcecutedTrial=i;
                    return;
                end
                
                Screen('FillRect',obj.PTB_win,obj.visualFieldBackgroundLuminance);
                obj.applyBackgound;
                Screen('Flip',obj.PTB_win);
                obj.sendTTL(2,false); %session start trigger (also triggers the recording start)
                obj.waitInterTrial(obj.interTrialDelay-(GetSecs-endSessionTime));
            end
            
            WaitSecs(obj.postSessionDelay);
            
            obj.sendTTL(1,false); %session end trigger

            disp('Session ended');
        end
        
        function outStats=getLastStimStatistics(obj,hFigure)
            outStats.props=obj.getProperties;
            
            figure;
            text(0.1,0.5,{'Statistics code not written','please add to method!!!'},'FontSize',20);
        end
        
        function cleanUp(obj)
            %clear previous textures
            if ~isempty(obj.movTex)
                Screen('Close',obj.movTex);
                obj.movTex=[];
            end
            if ~isempty(obj.movPtr)
                for iMovie=1:numel(obj.movPtr)
                    if obj.movPtr(iMovie)>0
                        Screen('CloseMovie',obj.movPtr(iMovie));
                    end
                end
                obj.movPtr=[];
            end
        end

        function obj=CMloadMovie(obj,srcHandle,eventData,hPanel)
            selection=VS_movie.chooseMovieSelection();
            if isempty(selection)
                disp('Selection cancelled. Previously loaded videos were kept.');
                return;
            end
            % Validate the entire selection before closing previous resources.
            obj.cleanUp;
            obj.resetMovieMetadata();
            obj.movPathName=selection.folder;
            try
                if strcmp(selection.kind,'movies')
                    obj.playAsImgSequence=false;
                    for n=1:selection.nVideos
                        obj.movieFileName=selection.fileNames{n};
                        obj.calculateVideoTextures(n);
                    end
                else
                    obj.playAsImgSequence=true;
                    obj.movieFileName=selection.fileNames;
                    obj.calculateVideoTextures(1);
                end
                obj.movieCatalog=selection.catalog;
                obj.nVideos=selection.nVideos;
            catch err
                obj.cleanUp;
                obj.resetMovieMetadata();
                rethrow(err);
            end
            fprintf('Loaded %d video stimulus/stimuli:\n',obj.nVideos);
            for n=1:obj.nVideos
                fprintf('  %d: %s\n',obj.movieCatalog(n).index,obj.movieCatalog(n).name);
            end
        end

        function props=getProperties(obj)
            props=getProperties@VStim(obj);
            movieMetadata=VS_movie.metadataForSequence(obj.movieCatalog,obj.movieSequence);
            props.movieCatalog=movieMetadata.movieCatalog;
            props.movieSequence=movieMetadata.movieSequence;
            props.movieTrialNames=movieMetadata.movieTrialNames;
            props.movieTrialPaths=movieMetadata.movieTrialPaths;
        end

        function resetMovieMetadata(obj)
            obj.movieCatalog=struct('index',{},'name',{},'folder',{},'fullPath',{}, ...
                'sourceType',{},'frameNames',{},'framePaths',{});
            obj.nVideos=0;
            obj.movieSequence=[];
            obj.movDuration=[]; obj.movFps=[];
            obj.movWidth=[]; obj.movHeight=[];
            obj.movFrameCount=[]; obj.movAspectRatio=[];
            obj.movieFileName=[]; obj.movPathName=[];
        end

        function refreshImageTextures(obj)
            % Streamed movies rotate when drawn; only image textures need rebuilding.
            if isempty(obj.movieCatalog) || ~strcmp(obj.movieCatalog(1).sourceType,'imageSequence')
                return;
            end
            obj.cleanUp;
            obj.movieFileName=obj.movieCatalog(1).frameNames;
            obj.movPathName=obj.movieCatalog(1).folder;
            obj.calculateVideoTextures(1);
        end
        
        function obj=calculateVideoTextures(obj,n,event,metaProp)
            disp(['preparing textures with rotation ' num2str(obj.rotation) ' !!!!']);
            if iscell(obj.movieFileName)
                nFiles=numel(obj.movieFileName);
            else
                nFiles=size(obj.movieFileName,1);
            end
            
            if nFiles>0
                
                if iscell(obj.movieFileName) %image sequence, including one selected frame
                    obj.movFrameCount(n)=nFiles;
                    obj.playAsImgSequence=true;
                    
                    for i=1:obj.movFrameCount(n)
                        I=imread(fullfile(obj.movPathName,obj.movieFileName{i}));
                        [M,N,l]=size(I);
                        
                        if obj.showOnFullScreen==1
                            obj.movTex(i,n)=Screen('MakeTexture', obj.PTB_win,I,obj.rotation);
                            obj.movWidth(n)=N;
                            obj.movHeight(n)=M;
                        elseif N>=M
                            cutPixels=round((N-M)/2);
                            obj.movTex(i,n)=Screen('MakeTexture', obj.PTB_win,I(:,(cutPixels+1):(end-cutPixels),:),obj.rotation);
                            obj.movWidth(n)=M;
                            obj.movHeight(n)=M;
                        else
                            cutPixels=round((M-N)/2);
                            obj.movTex(i,n)=Screen('MakeTexture', obj.PTB_win,I((cutPixels+1):(end-cutPixels),:,:),obj.rotation);
                            obj.movWidth(n)=N;
                            obj.movHeight(n)=N;
                        end
                        
                        fprintf('%d ',i);
                    end
                else %complete movie mode
                    if obj.playAsImgSequence && obj.isMovieFile(obj.movieFileName)
                        disp('Movie files are streamed from disk; not uploading the whole movie to memory.');
                        obj.playAsImgSequence=false;
                    end
                    if obj.playAsImgSequence
                        disp('Uploading video to memory...');
                        readerObj=VideoReader(fullfile(obj.movPathName,obj.movieFileName));
                        frameRatio=readerObj.FrameRate/(1/obj.ifi);
                        %frameRatio=1;
                        vid=read(readerObj);
                        [M,N,l,numF]=size(vid);
                        
                        obj.movFrameCount(n)=floor(numF./frameRatio);
                        disp('Calculating single frame textures:');
                        for i=1:obj.movFrameCount(n)
                            
                            if obj.showOnFullScreen==1
                                obj.movTex(i,n)=Screen('MakeTexture', obj.PTB_win,squeeze(vid(:,:,:,ceil(i*frameRatio))),obj.rotation);
                            elseif N>=M
                                cutPixels=round((N-M)/2);
                                obj.movTex(i,n)=Screen('MakeTexture', obj.PTB_win,squeeze(vid(:,(cutPixels+1):(end-cutPixels),:,ceil(i*frameRatio))),obj.rotation);
                            else
                                cutPixels=round((M-N)/2);
                                obj.movTex(i,n)=Screen('MakeTexture', obj.PTB_win,squeeze(vid(:,:,(cutPixels+1):(end-cutPixels),ceil(i*frameRatio))),obj.rotation);
                            end
                             fprintf('%d ',i);
                        end
                        delete(readerObj);
                    else
                        [obj.movPtr(n),obj.movDuration(n),obj.movFps(n),obj.movWidth(n),obj.movHeight(n),obj.movFrameCount(n),obj.movAspectRatio(n)]=...
                            Screen('OpenMovie',obj.PTB_win,fullfile(obj.movPathName,obj.movieFileName));
                    end
                    
                end
                fprintf('\n');
                disp(['Done preparing movie ' num2str(obj.movFrameCount) ' textures']);
            else
                disp('No video was chosen! Did not calculate textures');
            end
            
        end

        function dstRect=getMovieDestinationRect(obj,nMovie,screenIdx)
            if nargin<3
                screenIdx=1;
            end
            if obj.showOnFullScreen==1
                targetRect=obj.rect(screenIdx,:);
            else
                targetRect=obj.visualFieldRect(screenIdx,:);
            end
            if isempty(obj.movWidth) || isempty(obj.movHeight) || numel(obj.movWidth)<nMovie || obj.movWidth(nMovie)<=0 || obj.movHeight(nMovie)<=0
                dstRect=targetRect;
                return;
            end
            targetWidth=targetRect(3)-targetRect(1);
            targetHeight=targetRect(4)-targetRect(2);
            scale=min(targetWidth/obj.movWidth(nMovie),targetHeight/obj.movHeight(nMovie));
            drawWidth=round(obj.movWidth(nMovie)*scale);
            drawHeight=round(obj.movHeight(nMovie)*scale);
            dstRect=CenterRect([0 0 drawWidth drawHeight],targetRect);
        end

        function tf=isMovieFile(obj,fileName)
            tf=VS_movie.isSupportedMovieFile(fileName);
        end
        
        function obj=CMsaveVideoAsSingleImages(obj,srcHandle,eventData,hPanel)
            [fileName, pathName] = uiputfile('*.*','Choose file base name');
            
            disp('Exporting movie to single images...');
            frameIdx=[ones(1,obj.initialFrozenFrames) 1:obj.movFrameCount];
            f=figure;
            c=1;
            for j=frameIdx
                fprintf('%d ',j);
                % Update display
                Screen('DrawTexture',obj.PTB_win,obj.movTex(j,1),[],obj.getMovieDestinationRect(1,1),obj.rotation);
                obj.applyBackgound;
                
                Screen('Flip',obj.PTB_win);
                WaitSecs(0.1);
                imageArray=Screen('GetImage',obj.PTB_win);
                
                hh=imshow(imageArray);
                print(f,[pathName fileName num2str(c,'%.4d')],'-djpeg','-r200');
                delete(hh);
                c=c+1;
            end
            Screen('FillRect',obj.PTB_win,obj.visualFieldBackgroundLuminance);
            obj.applyBackgound;
            Screen('Flip',obj.PTB_win);
            WaitSecs(0.1);
            imageArray=Screen('GetImage',obj.PTB_win);
            hh=imshow(imageArray);
            print(f,[pathName fileName num2str(j+1,'%.4d')],'-djpeg','-r200');
        end
        
        %class constractor
        function obj=VS_movie(w,h)
            %get the visual stimulation methods
            obj = obj@VStim(w); %calling superclass constructor
            addlistener(obj,'rotation','PostSet',@(~,~) obj.refreshImageTextures());
        end
    end

    methods (Static)
        function selection=chooseMovieSelection(fileDialog)
            if nargin < 1, fileDialog=@uigetfile; end
            filters={ ...
                '*.avi;*.mp4;*.mov;*.mpg;*.mpeg;*.m4v;*.wmv;*.mj2;*.mkv;*.webm;*.ogv','Movie files'; ...
                '*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff;*.gif','Image sequence'; ...
                '*.*','All files'};
            [names,folder]=fileDialog(filters,'Select all videos to load','MultiSelect','on');
            selection=VS_movie.buildMovieSelection(names,folder);
        end

        function selection=buildMovieSelection(names,folder)
            selection=[];
            if isequal(names,0) || isequal(folder,0), return; end
            if ischar(names), names={names}; end
            if isstring(names), names=cellstr(names); end
            assert(iscell(names) && ~isempty(names) && ...
                all(cellfun(@(name) ischar(name) && isrow(name) && ~isempty(name),names)), ...
                'VS_movie:Selection','Select at least one file.');
            names=reshape(names,1,[]);
            folder=char(folder);
            movies=cellfun(@VS_movie.isSupportedMovieFile,names);
            images=false(size(names));
            for k=1:numel(names)
                [~,~,extension]=fileparts(names{k});
                images(k)=ismember(lower(extension),{'.png','.jpg','.jpeg','.bmp','.tif','.tiff','.gif'});
            end
            entry=struct('index',1,'name','','folder',folder,'fullPath','', ...
                'sourceType','','frameNames',{{}},'framePaths',{{}});
            if all(movies)
                kind='movies';
                catalog=repmat(entry,1,numel(names));
                for k=1:numel(names)
                    catalog(k).index=k;
                    catalog(k).name=names{k};
                    catalog(k).fullPath=fullfile(folder,names{k});
                    catalog(k).sourceType='movie';
                end
            elseif all(images)
                kind='imageSequence';
                frameNumbers=nan(size(names));
                for k=1:numel(names)
                    [~,base]=fileparts(names{k});
                    number=regexp(base,'\d+$','match','once');
                    if ~isempty(number), frameNumbers(k)=str2double(number); end
                end
                if all(isfinite(frameNumbers))
                    [~,order]=sort(frameNumbers);
                else
                    [~,order]=sort(lower(string(names)));
                end
                names=names(order);
                catalog=entry;
                catalog.name=sprintf('Image sequence (%d frames)',numel(names));
                catalog.sourceType='imageSequence';
                catalog.frameNames=names;
                catalog.framePaths=cellfun(@(name) fullfile(folder,name),names,'UniformOutput',false);
            else
                error('VS_movie:MixedOrUnsupportedFiles', ...
                    'Choose movie files together, or image frames together. Mixed and unsupported file types cannot be loaded.');
            end
            selection=struct('kind',kind,'fileNames',{names},'folder',folder, ...
                'nVideos',numel(catalog),'catalog',catalog);
        end

        function metadata=metadataForSequence(catalog,sequence)
            assert(isnumeric(sequence) && all(isfinite(sequence(:))) && ...
                all(sequence(:)==fix(sequence(:))) && all(sequence(:)>=1) && ...
                all(sequence(:)<=numel(catalog)), ...
                'VS_movie:MovieIndex','movieSequence must contain valid movieCatalog indices.');
            names=reshape({catalog(sequence).name},size(sequence));
            paths=reshape({catalog(sequence).fullPath},size(sequence));
            metadata=struct('movieCatalog',catalog,'movieSequence',sequence, ...
                'movieTrialNames',{names},'movieTrialPaths',{paths});
        end

        function tf=isSupportedMovieFile(fileName)
            [~,~,extension]=fileparts(fileName);
            tf=ismember(lower(extension),{'.avi','.mp4','.mov','.mpg','.mpeg','.m4v','.wmv','.mj2','.mkv','.webm','.ogv'});
        end
    end
end %EOF
