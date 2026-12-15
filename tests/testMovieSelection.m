function tests = testMovieSelection
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
root=fileparts(fileparts(mfilename('fullpath')));
oldPath=path;
addpath(root,genpath(fullfile(root,'VStim')));
testCase.addTeardown(@() path(oldPath));
end

function testSeveralMoviesAreSeparateStimuliInReturnedOrder(testCase)
folder=fullfile(tempdir,'movie selection');
selection=VS_movie.buildMovieSelection({'second.MP4','first.avi','third.mov'},folder);
verifyEqual(testCase,selection.nVideos,3);
verifyEqual(testCase,selection.kind,'movies');
verifyEqual(testCase,[selection.catalog.index],1:3);
verifyEqual(testCase,{selection.catalog.name},{'second.MP4','first.avi','third.mov'});
verifyEqual(testCase,selection.catalog(2).fullPath,fullfile(folder,'first.avi'));
verifyTrue(testCase,all(strcmp({selection.catalog.sourceType},'movie')));
end

function testOneMovieUsesTheSameCatalogFormat(testCase)
selection=VS_movie.buildMovieSelection('clip.mp4',tempdir);
verifyEqual(testCase,selection.nVideos,1);
verifyEqual(testCase,selection.fileNames,{'clip.mp4'});
verifyEqual(testCase,selection.catalog.index,1);
end

function testDialogIsCalledOnceWithMultiSelectEnabled(testCase)
calls=0;
selection=VS_movie.chooseMovieSelection(@dialog);
verifyEqual(testCase,calls,1);
verifyEqual(testCase,selection.nVideos,3);
    function [names,folder]=dialog(varargin)
        calls=calls+1;
        option=find(strcmp(varargin,'MultiSelect'),1);
        verifyNotEmpty(testCase,option);
        verifyEqual(testCase,varargin{option+1},'on');
        names={'one.mp4','two.mp4','three.mp4'};
        folder=tempdir;
    end
end

function testCancellationReturnsBeforeReplacingSelection(testCase)
selection=VS_movie.chooseMovieSelection(@cancelDialog);
verifyEmpty(testCase,selection);
end

function [names,folder]=cancelDialog(varargin) %#ok<INUSD>
names=0; folder=0;
end

function testImageFramesRemainOneStimulusAndSortByFrameNumber(testCase)
selection=VS_movie.buildMovieSelection({'scene_F1000.png','scene_F002.png','scene_F010.png'},tempdir);
verifyEqual(testCase,selection.nVideos,1);
verifyEqual(testCase,selection.kind,'imageSequence');
verifyEqual(testCase,selection.fileNames,{'scene_F002.png','scene_F010.png','scene_F1000.png'});
verifyEqual(testCase,selection.catalog.frameNames,selection.fileNames);
verifyEqual(testCase,selection.catalog.framePaths{1},fullfile(tempdir,'scene_F002.png'));
end

function testSingleImageIsAnImageSequence(testCase)
selection=VS_movie.buildMovieSelection('one.png',tempdir);
verifyEqual(testCase,selection.kind,'imageSequence');
verifyEqual(testCase,selection.nVideos,1);
verifyEqual(testCase,selection.fileNames,{'one.png'});
end

function testImagesWithoutFrameNumbersUseNameOrder(testCase)
selection=VS_movie.buildMovieSelection({'z.png','a.png'},tempdir);
verifyEqual(testCase,selection.fileNames,{'a.png','z.png'});
end

function testMixedAndUnsupportedSelectionsAreRejected(testCase)
verifyError(testCase,@() VS_movie.buildMovieSelection({'one.mp4','two.png'},tempdir), ...
    'VS_movie:MixedOrUnsupportedFiles');
verifyError(testCase,@() VS_movie.buildMovieSelection('readme.txt',tempdir), ...
    'VS_movie:MixedOrUnsupportedFiles');
end

function testMetadataMatchesTrialIndicesAfterRandomizationAndRepetition(testCase)
selection=VS_movie.buildMovieSelection({'one.mp4','two.mp4','three.mp4'},tempdir);
metadata=VS_movie.metadataForSequence(selection.catalog,[3 1 3 2]);
verifyEqual(testCase,metadata.movieSequence,[3 1 3 2]);
verifyEqual(testCase,metadata.movieTrialNames,{'three.mp4','one.mp4','three.mp4','two.mp4'});
verifyEqual(testCase,metadata.movieTrialPaths{2},fullfile(tempdir,'one.mp4'));
verifyEqual(testCase,[metadata.movieCatalog.index],1:3);
end

function testCatalogAndTrialMappingSurviveMATFileSave(testCase)
folder=testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
selection=VS_movie.buildMovieSelection({'one.mp4','two.mp4'},folder.Folder);
VSMetaData=VS_movie.metadataForSequence(selection.catalog,[2 1 2]);
target=fullfile(folder.Folder,'movie-metadata.mat');
save(target,'VSMetaData','-v7.3');
saved=load(target);
verifyEqual(testCase,saved.VSMetaData.movieCatalog,selection.catalog);
verifyEqual(testCase,saved.VSMetaData.movieTrialNames,{'two.mp4','one.mp4','two.mp4'});
verifyEqual(testCase,saved.VSMetaData.movieTrialPaths{1},fullfile(folder.Folder,'two.mp4'));
end

function testOutOfRangeTrialIndicesAreRejected(testCase)
selection=VS_movie.buildMovieSelection('one.mp4',tempdir);
verifyError(testCase,@() VS_movie.metadataForSequence(selection.catalog,[1 2]),'VS_movie:MovieIndex');
verifyError(testCase,@() VS_movie.metadataForSequence(selection.catalog,0),'VS_movie:MovieIndex');
end

function testMetadataBeforeLoadingIsEmpty(testCase)
selection=VS_movie.buildMovieSelection('one.mp4',tempdir);
metadata=VS_movie.metadataForSequence(selection.catalog([]),[]);
verifyEmpty(testCase,metadata.movieCatalog);
verifyEmpty(testCase,metadata.movieTrialPaths);
end
